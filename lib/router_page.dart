import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:webview_flutter/webview_flutter.dart';

import 'main.dart';
import 'scripts.dart';
import 'vendors.dart';

class Dev {
  final String mac;
  String ip;
  String name;
  bool manual;
  bool selected;
  Dev(this.mac, {this.ip = '', this.name = '', this.manual = false, this.selected = false});
  Map<String, dynamic> toJson() => {'mac': mac, 'name': name};
}

class RouterPage extends StatefulWidget {
  final String host, user, pass, phoneIp;
  final Vendor vendor;
  const RouterPage({super.key, required this.host, required this.vendor,
      required this.user, required this.pass, required this.phoneIp});
  @override
  State<RouterPage> createState() => _RouterPageState();
}

class _RouterPageState extends State<RouterPage> {
  late final WebViewController _web;
  late Vendor _vendor;
  final List<Dev> _devs = [];
  Completer<void>? _pageDone;
  Completer<Map<String, dynamic>>? _msg;
  String? _msgType;
  bool _started = false, _busy = false;
  int _tab = 0;
  int _progress = 0;
  String _status = 'Opening router...';
  String _url = '';

  VendorInfo get _info => vendors[_vendor]!;

  @override
  void initState() {
    super.initState();
    _vendor = widget.vendor;
    _loadManual();
    _web = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..addJavaScriptChannel('NexMAC', onMessageReceived: _onMsg)
      ..setNavigationDelegate(NavigationDelegate(
        onProgress: (p) { if (mounted) setState(() => _progress = p); },
        onPageFinished: (url) {
          if (mounted) setState(() => _url = url);
          if (_pageDone != null && !_pageDone!.isCompleted) _pageDone!.complete();
          if (!_started) { _started = true; _autoFlow(); }
        },
        onHttpAuthRequest: (HttpAuthRequest req) =>
            req.onProceed(WebViewCredential(user: widget.user, password: widget.pass)),
        onWebResourceError: (e) {
          if (e.isForMainFrame == true && !_started) {
            setState(() => _status = 'Cannot open http://${widget.host} — are you on this router\'s WiFi?');
          }
        },
      ))
      ..loadRequest(Uri.parse('http://${widget.host}/'));
  }

  // ---------- plumbing ----------
  void _onMsg(JavaScriptMessage m) {
    try {
      final data = jsonDecode(m.message) as Map<String, dynamic>;
      if (_msg != null && !_msg!.isCompleted && data['type'] == _msgType) _msg!.complete(data);
    } catch (_) {}
  }

  Future<Map<String, dynamic>?> _js(String code, String type, {int secs = 6}) async {
    _msgType = type;
    _msg = Completer();
    try {
      await _web.runJavaScript(code);
      return await _msg!.future.timeout(Duration(seconds: secs));
    } catch (_) {
      return null;
    }
  }

  Future<void> _waitPage([int secs = 12]) async {
    try { await _pageDone?.future.timeout(Duration(seconds: secs)); } catch (_) {}
  }

  Future<void> _open(String url) async {
    _pageDone = Completer();
    await _web.loadRequest(Uri.parse(url));
    await _waitPage();
    await Future.delayed(const Duration(milliseconds: 1800)); // let frames / JS UIs render
  }

  Future<String> _base() async {
    final cur = await _web.currentUrl() ?? '';
    final i = cur.indexOf('/userRpm/');
    if (i > 0) return cur.substring(0, i); // TP-Link old firmware keeps a session id in the path
    return 'http://${widget.host}';
  }

  void _say(String s) { if (mounted) setState(() => _status = s); }

  // ---------- main flow ----------
  Future<void> _autoFlow() async {
    setState(() => _busy = true);
    await Future.delayed(const Duration(milliseconds: 1500));
    if (_vendor == Vendor.auto) {
      try {
        final html = await _web.runJavaScriptReturningResult(
            'document.title+" "+document.documentElement.outerHTML.substring(0,30000)');
        _vendor = detectFromText(html.toString());
        if (_vendor != Vendor.auto) _say('Detected ${_info.name}');
      } catch (_) {}
    }
    _say('Logging in...');
    _pageDone = Completer();
    final r = await _js(loginJs(widget.user, widget.pass), 'login');
    if (r != null && r['state'] == 'submitted') {
      await _waitPage(10);
      await Future.delayed(const Duration(milliseconds: 2500));
      final c = await _js(checkLoginJs, 'check');
      if (c != null && c['pw'] == true) {
        _say('Login failed — check username/password in the Router tab.');
        setState(() { _busy = false; _tab = 1; });
        return;
      }
    }
    _say('Logged in. Reading connected devices...');
    await _findDevices();
    setState(() => _busy = false);
  }

  Future<void> _findDevices() async {
    setState(() => _busy = true);
    int before = _devs.where((d) => !d.manual).length;
    final base = await _base();
    for (final p in _info.devicePages) {
      _say('Checking $p');
      await _open('$base$p');
      await _scan(quiet: true);
    }
    await _scan(quiet: true);
    final n = _devs.where((d) => !d.manual).length - before;
    _say(n > 0 || _devs.any((d) => !d.manual)
        ? 'Found ${_devs.where((d) => !d.manual).length} device MAC(s). Tick devices to allow.'
        : 'No devices found automatically. Open the device list page in the Router tab, then tap "Scan page".');
    setState(() => _busy = false);
  }

  Future<void> _scan({bool quiet = false}) async {
    final r = await _js(scanJs, 'scan');
    final list = (r?['list'] as List?) ?? [];
    int added = 0;
    for (final e in list) {
      final mac = normMac('${e['mac']}');
      if (mac == null) continue;
      final ex = _devs.where((d) => d.mac == mac);
      if (ex.isEmpty) {
        _devs.add(Dev(mac, ip: '${e['ip'] ?? ''}', name: '${e['name'] ?? ''}'));
        added++;
      } else {
        final d = ex.first;
        if (d.ip.isEmpty) d.ip = '${e['ip'] ?? ''}';
        if (d.name.isEmpty) d.name = '${e['name'] ?? ''}';
      }
    }
    _sortDevs();
    if (!quiet) _say(added > 0 ? 'Added $added MAC(s) from this page' : 'No new MACs on this page');
    if (mounted) setState(() {});
  }

  bool _isPhone(Dev d) => d.ip.isNotEmpty && d.ip == widget.phoneIp;

  void _sortDevs() {
    _devs.sort((a, b) {
      if (_isPhone(a) != _isPhone(b)) return _isPhone(a) ? -1 : 1;
      if (a.ip.isEmpty != b.ip.isEmpty) return a.ip.isEmpty ? 1 : -1;
      return a.mac.compareTo(b.mac);
    });
  }

  // ---------- manual MACs ----------
  Future<void> _loadManual() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString('manualMacs');
    if (raw == null) return;
    for (final e in (jsonDecode(raw) as List)) {
      final mac = normMac('${e['mac']}');
      if (mac != null && !_devs.any((d) => d.mac == mac)) {
        _devs.add(Dev(mac, name: '${e['name'] ?? ''}', manual: true));
      }
    }
    if (mounted) setState(() {});
  }

  Future<void> _saveManual() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('manualMacs', jsonEncode(_devs.where((d) => d.manual).map((d) => d.toJson()).toList()));
  }

  Future<void> _addManual() async {
    final macCtl = TextEditingController();
    final nameCtl = TextEditingController();
    String? err;
    final ok = await showDialog<bool>(context: context, builder: (c) => StatefulBuilder(
      builder: (c, setD) => AlertDialog(
        backgroundColor: kCard,
        title: const Text('Add MAC manually', style: TextStyle(fontSize: 16)),
        contentPadding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(controller: macCtl, autofocus: true, textCapitalization: TextCapitalization.characters,
              decoration: InputDecoration(labelText: 'MAC (AA:BB:CC:DD:EE:FF)', errorText: err)),
          const SizedBox(height: 8),
          TextField(controller: nameCtl, decoration: const InputDecoration(labelText: 'Name (optional)')),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
          FilledButton(onPressed: () {
            if (normMac(macCtl.text) == null) { setD(() => err = 'Invalid MAC — need 12 hex digits'); return; }
            Navigator.pop(c, true);
          }, child: const Text('Add')),
        ],
      )));
    if (ok != true) return;
    final mac = normMac(macCtl.text)!;
    final ex = _devs.where((d) => d.mac == mac);
    if (ex.isNotEmpty) {
      ex.first.selected = true;
      if (nameCtl.text.isNotEmpty) ex.first.name = nameCtl.text;
    } else {
      _devs.add(Dev(mac, name: nameCtl.text, manual: true, selected: true));
    }
    await _saveManual();
    setState(() {});
  }

  // ---------- apply whitelist ----------
  Future<void> _apply() async {
    final sel = _devs.where((d) => d.selected).toList();
    if (sel.isEmpty) { _snack('Tick at least one device or add a MAC'); return; }
    final phone = _devs.where(_isPhone).toList();
    if (phone.isEmpty || !phone.first.selected) {
      final go = await _confirm('Your phone is not in the list',
          phone.isEmpty
              ? 'The router did not show this phone\'s MAC. With a whitelist, any device not in the list (maybe this phone too) will be disconnected. Continue?'
              : 'This phone (${phone.first.mac}) is not ticked. After applying, it will be disconnected from WiFi. Continue anyway?',
          'Continue');
      if (go != true) return;
    }
    final mode = await showDialog<String>(context: context, builder: (c) => SimpleDialog(
      backgroundColor: kCard,
      title: const Text('MAC filter page', style: TextStyle(fontSize: 16)),
      children: [
        SimpleDialogOption(onPressed: () => Navigator.pop(c, 'auto'),
            child: const Text('Find it automatically')),
        SimpleDialogOption(onPressed: () => Navigator.pop(c, 'current'),
            child: const Text('Use the page open in Router tab')),
      ],
    ));
    if (mode == null) return;
    setState(() => _busy = true);

    String? filterUrl;
    if (mode == 'current') {
      filterUrl = await _web.currentUrl();
    } else {
      final base = await _base();
      for (final p in _info.filterPages) {
        _say('Looking for MAC filter page: $p');
        await _open('$base$p');
        final r = await _js(probeFilterJs, 'probe');
        if (r != null && r['ok'] == true) { filterUrl = '$base$p'; break; }
      }
    }
    if (filterUrl == null) {
      setState(() { _busy = false; _tab = 1; });
      _say('MAC filter page not found. Open it in the Router tab, then Apply → "Use the page open".');
      return;
    }

    final log = <String>[];
    for (var i = 0; i < sel.length; i++) {
      final d = sel[i];
      _say('Adding ${d.mac}  (${i + 1}/${sel.length})');
      if (i > 0 || mode == 'current') await _open(filterUrl);
      _pageDone = Completer();
      final r = await _js(fillJs(d.mac, d.name, i == 0, _info.sep), 'fill', secs: 10);
      await _waitPage(5);
      await Future.delayed(const Duration(milliseconds: 1200));
      final notes = ((r?['notes'] as List?) ?? ['No reply from page']).join(', ');
      log.add('${r?['ok'] == true ? '✓' : '✗'} ${d.mac}: $notes');
    }
    setState(() { _busy = false; });
    _say('Done. Check the Router tab to confirm the whitelist.');
    if (!mounted) return;
    await showDialog(context: context, builder: (c) => AlertDialog(
      backgroundColor: kCard,
      title: const Text('Whitelist result', style: TextStyle(fontSize: 16)),
      content: SingleChildScrollView(child: Text(log.join('\n\n'), style: const TextStyle(fontSize: 12))),
      actions: [FilledButton(onPressed: () { Navigator.pop(c); setState(() => _tab = 1); },
          child: const Text('Verify in Router tab'))],
    ));
    _open(filterUrl);
  }

  Future<bool?> _confirm(String t, String m, String yes) => showDialog<bool>(context: context,
      builder: (c) => AlertDialog(
        backgroundColor: kCard,
        title: Text(t, style: const TextStyle(fontSize: 16)),
        content: Text(m, style: const TextStyle(fontSize: 13)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(yes)),
        ]));

  void _snack(String s) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(s), duration: const Duration(seconds: 2)));

  // ---------- UI ----------
  @override
  Widget build(BuildContext context) {
    final selCount = _devs.where((d) => d.selected).length;
    return Scaffold(
      appBar: AppBar(
        titleSpacing: 0,
        title: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(_info.id == Vendor.auto ? 'Router' : _info.name, style: const TextStyle(fontSize: 16)),
          Text(widget.host, style: const TextStyle(fontSize: 11, color: kText2)),
        ]),
        bottom: PreferredSize(preferredSize: const Size.fromHeight(2), child: _busy || _progress < 100
            ? LinearProgressIndicator(minHeight: 2, value: _busy ? null : _progress / 100)
            : const SizedBox(height: 2)),
      ),
      body: Column(children: [
        Container(width: double.infinity, color: const Color(0xFF0B1220),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
          child: Text(_status, style: const TextStyle(fontSize: 12, color: kCyan))),
        Expanded(child: IndexedStack(index: _tab, children: [_devicesTab(), _routerTab()])),
      ]),
      bottomNavigationBar: NavigationBar(
        height: 56,
        selectedIndex: _tab,
        labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
        onDestinationSelected: (i) => setState(() => _tab = i),
        destinations: const [
          NavigationDestination(icon: Icon(Icons.devices), label: 'Devices'),
          NavigationDestination(icon: Icon(Icons.web), label: 'Router'),
        ],
      ),
      floatingActionButton: _tab == 0 ? FloatingActionButton.extended(
        onPressed: _busy ? null : _apply,
        backgroundColor: _busy ? Colors.grey : kCyan,
        foregroundColor: Colors.black,
        icon: const Icon(Icons.verified_user),
        label: Text('Apply Whitelist ($selCount)'),
      ) : null,
    );
  }

  Widget _devicesTab() {
    return Column(children: [
      Padding(padding: const EdgeInsets.fromLTRB(10, 6, 10, 2), child: Row(children: [
        Expanded(child: OutlinedButton.icon(onPressed: _busy ? null : _findDevices,
            icon: const Icon(Icons.radar, size: 16), label: const Text('Find', style: TextStyle(fontSize: 12)))),
        const SizedBox(width: 6),
        Expanded(child: OutlinedButton.icon(onPressed: _busy ? null : () => _scan(),
            icon: const Icon(Icons.document_scanner, size: 16), label: const Text('Scan page', style: TextStyle(fontSize: 12)))),
        const SizedBox(width: 6),
        Expanded(child: OutlinedButton.icon(onPressed: _addManual,
            icon: const Icon(Icons.add, size: 16), label: const Text('Add MAC', style: TextStyle(fontSize: 12)))),
      ])),
      if (_devs.isNotEmpty) Padding(padding: const EdgeInsets.symmetric(horizontal: 12),
        child: Row(children: [
          Text('${_devs.length} devices', style: const TextStyle(fontSize: 11, color: kText2)),
          const Spacer(),
          TextButton(style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
              onPressed: () => setState(() { final all = _devs.every((d) => d.selected); for (final d in _devs) { d.selected = !all; } }),
              child: const Text('Select all', style: TextStyle(fontSize: 12))),
        ])),
      Expanded(child: _devs.isEmpty
          ? const Center(child: Padding(padding: EdgeInsets.all(24), child: Text(
              'No devices yet.\nWait for login, tap Find, or add a MAC manually.',
              textAlign: TextAlign.center, style: TextStyle(color: kText2))))
          : ListView.separated(
              padding: const EdgeInsets.fromLTRB(8, 0, 8, 80),
              itemCount: _devs.length,
              separatorBuilder: (_, __) => const SizedBox(height: 4),
              itemBuilder: (_, i) => _devTile(_devs[i]),
            )),
    ]);
  }

  Widget _devTile(Dev d) {
    final phone = _isPhone(d);
    return Material(
      color: kCard,
      borderRadius: BorderRadius.circular(10),
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: () => setState(() => d.selected = !d.selected),
        onLongPress: () { Clipboard.setData(ClipboardData(text: d.mac)); _snack('Copied ${d.mac}'); },
        child: Padding(padding: const EdgeInsets.fromLTRB(2, 4, 4, 4), child: Row(children: [
          Checkbox(value: d.selected, visualDensity: VisualDensity.compact,
              onChanged: (v) => setState(() => d.selected = v ?? false)),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Text(d.mac, style: const TextStyle(fontFamily: 'monospace', fontSize: 14, fontWeight: FontWeight.w600)),
              if (phone) _badge('THIS PHONE', kCyan),
              if (d.manual) _badge('MANUAL', kViolet),
            ]),
            Text([if (d.name.isNotEmpty) d.name, if (d.ip.isNotEmpty) d.ip].join('  •  ').isEmpty
                ? '—' : [if (d.name.isNotEmpty) d.name, if (d.ip.isNotEmpty) d.ip].join('  •  '),
                style: const TextStyle(fontSize: 11, color: kText2), overflow: TextOverflow.ellipsis),
          ])),
          if (d.manual) IconButton(visualDensity: VisualDensity.compact, icon: const Icon(Icons.delete_outline, size: 18),
              onPressed: () { setState(() => _devs.remove(d)); _saveManual(); }),
        ])),
      ),
    );
  }

  Widget _badge(String t, Color c) => Container(
        margin: const EdgeInsets.only(left: 6),
        padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
        decoration: BoxDecoration(color: c.withOpacity(0.15), borderRadius: BorderRadius.circular(4)),
        child: Text(t, style: TextStyle(fontSize: 9, color: c, fontWeight: FontWeight.w700)),
      );

  Widget _routerTab() {
    return Column(children: [
      Container(color: const Color(0xFF0B1220), child: Row(children: [
        IconButton(visualDensity: VisualDensity.compact, icon: const Icon(Icons.arrow_back, size: 18),
            onPressed: () async { if (await _web.canGoBack()) _web.goBack(); }),
        IconButton(visualDensity: VisualDensity.compact, icon: const Icon(Icons.refresh, size: 18),
            onPressed: () => _web.reload()),
        IconButton(visualDensity: VisualDensity.compact, icon: const Icon(Icons.home_outlined, size: 18),
            onPressed: () => _web.loadRequest(Uri.parse('http://${widget.host}/'))),
        Expanded(child: Text(_url, maxLines: 1, overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 11, color: kText2))),
        TextButton(onPressed: _busy ? null : () async { await _scan(); setState(() => _tab = 0); },
            child: const Text('Scan page', style: TextStyle(fontSize: 12))),
      ])),
      Expanded(child: WebViewWidget(controller: _web)),
    ]);
  }
}
