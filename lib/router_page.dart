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
  String conn; // 'wifi' | 'eth' | ''
  String band; // '2.4G' | '5G' | ''
  bool manual;
  bool selected;
  Dev(this.mac, {this.ip = '', this.name = '', this.conn = '', this.band = '',
      this.manual = false, this.selected = false});

  /// Locally-administered (random/private) MAC — Android 10+/iOS phones use these on WiFi.
  bool get privateMac => '26AE'.contains(mac[1]);

  (String, IconData) get kind {
    final n = name.toLowerCase();
    if (RegExp(r'iphone|ipad|ios').hasMatch(n)) return ('iPhone/iPad', Icons.phone_iphone);
    if (RegExp(r'android|redmi|xiaomi|poco|galaxy|samsung|sm-|oppo|vivo|realme|infinix|tecno|itel|huawei|honor|nokia|pixel|oneplus|moto|phone').hasMatch(n)) {
      return ('Android', Icons.phone_android);
    }
    if (RegExp(r'desktop-|laptop-|^pc|-pc|windows|win-|macbook|imac|thinkpad|dell|hp-|lenovo|asus|acer').hasMatch(n)) {
      return ('PC/Laptop', Icons.computer);
    }
    if (RegExp(r'tv|chromecast|firestick|roku|box|lg-|sony').hasMatch(n)) return ('TV/Box', Icons.tv);
    if (RegExp(r'router|tp-link|tplink|tenda|zte|ont|onu|ap-|repeater|extender|mercusys|dlink').hasMatch(n)) {
      return ('Router/AP', Icons.router);
    }
    if (RegExp(r'cam|ipc|dvr|nvr|hikvision|dahua|ezviz|imou').hasMatch(n)) return ('Camera', Icons.videocam);
    if (RegExp(r'printer|epson|canon|brother').hasMatch(n)) return ('Printer', Icons.print);
    if (privateMac) return ('Phone (private MAC)', Icons.smartphone);
    return ('Device', Icons.devices_other);
  }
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
  String _filter = 'all';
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
    final paths = <String>{..._info.devicePages, ...vendors.values.expand((v) => v.devicePages)}
        .where((p) => !p.contains('#')).toList();
    _say('Reading device lists from router...');
    await _scan(quiet: true); // current page
    await _scan(quiet: true, code: fetchScanJs(paths.map((p) => '$base$p').toList()));
    if (!_devs.any((d) => !d.manual)) {
      for (final p in _info.devicePages) {
        _say('Checking $p');
        await _open('$base$p');
        await _scan(quiet: true);
      }
      _open('$base/');
    }
    final n = _devs.where((d) => !d.manual).length - before;
    _say(n > 0 || _devs.any((d) => !d.manual)
        ? 'Found ${_devs.where((d) => !d.manual).length} device MAC(s). Tick devices to allow.'
        : 'No devices found automatically. Open the device list page in the Router tab, then tap "Scan page".');
    setState(() => _busy = false);
  }

  Future<void> _scan({bool quiet = false, String? code}) async {
    final r = await _js(code ?? scanJs, 'scan', secs: code == null ? 6 : 20);
    final list = (r?['list'] as List?) ?? [];
    int added = 0;
    for (final e in list) {
      final mac = normMac('${e['mac']}');
      if (mac == null) continue;
      final ex = _devs.where((d) => d.mac == mac);
      if (ex.isEmpty) {
        _devs.add(Dev(mac, ip: '${e['ip'] ?? ''}', name: '${e['name'] ?? ''}',
            conn: '${e['conn'] ?? ''}', band: '${e['band'] ?? ''}'));
        added++;
      } else {
        final d = ex.first;
        if (d.ip.isEmpty) d.ip = '${e['ip'] ?? ''}';
        if (d.name.isEmpty) d.name = '${e['name'] ?? ''}';
        if (d.conn.isEmpty) d.conn = '${e['conn'] ?? ''}';
        if (d.band.isEmpty) d.band = '${e['band'] ?? ''}';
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
      int r(Dev d) => d.conn == 'eth' ? 0 : d.conn == 'wifi' ? 1 : 2;
      if (r(a) != r(b)) return r(a) - r(b);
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
        title: Row(children: [
          Image.asset('assets/logo.png', width: 30, height: 30),
          const SizedBox(width: 8),
          Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(_info.id == Vendor.auto ? 'Router' : _info.name, style: const TextStyle(fontSize: 16)),
          Text(widget.host, style: const TextStyle(fontSize: 11, color: kText2)),
        ]),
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
      if (_devs.isNotEmpty) Padding(padding: const EdgeInsets.fromLTRB(10, 2, 6, 0),
        child: Row(children: [
          _chip('all', 'All', _devs.length, Icons.apps),
          _chip('wifi', 'WiFi', _devs.where((d) => d.conn == 'wifi').length, Icons.wifi),
          _chip('eth', 'Ethernet', _devs.where((d) => d.conn == 'eth').length, Icons.settings_ethernet),
          const Spacer(),
          TextButton(style: TextButton.styleFrom(visualDensity: VisualDensity.compact, padding: const EdgeInsets.symmetric(horizontal: 6)),
              onPressed: () => setState(() { final v = _shown; final all = v.every((d) => d.selected); for (final d in v) { d.selected = !all; } }),
              child: const Text('Select all', style: TextStyle(fontSize: 12))),
        ])),
      Expanded(child: _devs.isEmpty
          ? const Center(child: Padding(padding: EdgeInsets.all(24), child: Text(
              'No devices yet.\nWait for login, tap Find, or add a MAC manually.',
              textAlign: TextAlign.center, style: TextStyle(color: kText2))))
          : ListView(
              padding: const EdgeInsets.fromLTRB(8, 0, 8, 80),
              children: _grouped(),
            )),
    ]);
  }

  List<Dev> get _shown => _devs.where((d) => _filter == 'all' || d.conn == _filter).toList();

  Widget _chip(String id, String label, int n, IconData ic) {
    final on = _filter == id;
    return Padding(padding: const EdgeInsets.only(right: 6), child: InkWell(
      borderRadius: BorderRadius.circular(20),
      onTap: () => setState(() => _filter = id),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(
          color: on ? kCyan.withOpacity(0.18) : kCard,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: on ? kCyan : const Color(0xFF1E2A44))),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(ic, size: 13, color: on ? kCyan : kText2),
          const SizedBox(width: 4),
          Text('$label $n', style: TextStyle(fontSize: 11, color: on ? kCyan : kText2)),
        ]),
      )));
  }

  List<Widget> _grouped() {
    final out = <Widget>[];
    for (final g in const [('eth', 'ETHERNET (LAN CABLE)', Icons.settings_ethernet),
        ('wifi', 'WIFI', Icons.wifi), ('', 'UNKNOWN CONNECTION / MANUAL', Icons.help_outline)]) {
      final list = _shown.where((d) => d.conn == g.$1).toList();
      if (list.isEmpty) continue;
      out.add(Padding(padding: const EdgeInsets.fromLTRB(4, 6, 4, 3), child: Row(children: [
        Icon(g.$3, size: 13, color: kText2),
        const SizedBox(width: 5),
        Text('${g.$2}  •  ${list.length}', style: const TextStyle(fontSize: 10.5, color: kText2, letterSpacing: 1.1)),
      ])));
      for (final d in list) {
        out.add(Padding(padding: const EdgeInsets.only(bottom: 4), child: _devTile(d)));
      }
    }
    return out;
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
          Container(width: 32, height: 32, margin: const EdgeInsets.only(right: 8),
            decoration: BoxDecoration(color: kCyan.withOpacity(0.10), borderRadius: BorderRadius.circular(8)),
            child: Icon(d.kind.$2, size: 18, color: phone ? kCyan : const Color(0xFFB8C7DD))),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Text(d.mac, style: const TextStyle(fontFamily: 'monospace', fontSize: 14, fontWeight: FontWeight.w600)),
              if (phone) _badge('THIS PHONE', kCyan),
              if (d.conn == 'wifi') _badge(d.band.isEmpty ? 'WIFI' : 'WIFI ${d.band}', const Color(0xFF34D399)),
              if (d.conn == 'eth') _badge('LAN', const Color(0xFFFBBF24)),
              if (d.manual) _badge('MANUAL', kViolet),
            ]),
            Text([if (d.name.isNotEmpty) d.name, d.kind.$1, if (d.ip.isNotEmpty) d.ip].join('  •  '),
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
