import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:network_info_plus/network_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'router_page.dart';
import 'vendors.dart';

void main() => runApp(const NexMacApp());

const kBg = Color(0xFF070B14);
const kCard = Color(0xFF0F1626);
const kCyan = Color(0xFF00E5FF);
const kViolet = Color(0xFF8B5CF6);
const kText2 = Color(0xFF8FA3BF);

class NexMacApp extends StatelessWidget {
  const NexMacApp({super.key});
  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'NexMAC',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        brightness: Brightness.dark,
        scaffoldBackgroundColor: kBg,
        colorScheme: const ColorScheme.dark(primary: kCyan, secondary: kViolet, surface: kCard),
        visualDensity: VisualDensity.compact,
        appBarTheme: const AppBarTheme(backgroundColor: kBg, elevation: 0, centerTitle: false),
        inputDecorationTheme: InputDecorationTheme(
          isDense: true,
          filled: true,
          fillColor: const Color(0xFF0B1220),
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(10),
              borderSide: const BorderSide(color: Color(0xFF1E2A44))),
          enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(10),
              borderSide: const BorderSide(color: Color(0xFF1E2A44))),
        ),
      ),
      home: const HomePage(),
    );
  }
}

class HomePage extends StatefulWidget {
  const HomePage({super.key});
  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  final _ipCtl = TextEditingController();
  String _phoneIp = '...';
  Vendor _vendor = Vendor.auto;
  String _status = '';
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _loadNet();
  }

  Future<void> _loadNet() async {
    final info = NetworkInfo();
    String? ip, gw;
    try { ip = await info.getWifiIP(); } catch (_) {}
    try { gw = await info.getWifiGatewayIP(); } catch (_) {}
    if ((gw == null || gw.isEmpty || gw == '0.0.0.0') && ip != null && ip.contains('.')) {
      final p = ip.split('.');
      gw = '${p[0]}.${p[1]}.${p[2]}.1';
    }
    final prefs = await SharedPreferences.getInstance();
    setState(() {
      _phoneIp = ip ?? 'Not on WiFi';
      _ipCtl.text = gw ?? prefs.getString('lastRouter') ?? '192.168.1.1';
    });
    _detect();
  }

  Future<void> _detect() async {
    final cands = <String>{_ipCtl.text.trim(), '192.168.100.1', '192.168.1.1', '192.168.0.1'}
      ..removeWhere((e) => e.isEmpty);
    setState(() { _busy = true; _status = 'Detecting router...'; });
    for (final host in cands) {
      try {
        final r = await http.get(Uri.parse('http://$host/')).timeout(const Duration(seconds: 4));
        final v = detectFromText('${r.body} ${r.headers['server'] ?? ''} ${r.headers['www-authenticate'] ?? ''}');
        setState(() {
          _ipCtl.text = host;
          _vendor = v;
          _status = v == Vendor.auto
              ? 'Router found at $host — brand not recognised, pick it below'
              : '${vendors[v]!.name} found at $host';
        });
        break;
      } catch (_) {
        setState(() => _status = 'No router reply at $host');
      }
    }
    setState(() => _busy = false);
  }

  Future<void> _connect() async {
    final info = vendors[_vendor]!;
    final prefs = await SharedPreferences.getInstance();
    final host = _ipCtl.text.trim();
    final userCtl = TextEditingController(text: prefs.getString('user_$host') ?? info.user);
    final passCtl = TextEditingController(text: _vendor == Vendor.auto ? '' : info.pass);
    bool hide = true;
    if (!mounted) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => StatefulBuilder(builder: (c, setD) => AlertDialog(
        backgroundColor: kCard,
        title: Text('Router login — ${info.name}', style: const TextStyle(fontSize: 16)),
        contentPadding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(controller: userCtl, decoration: const InputDecoration(labelText: 'Username')),
          const SizedBox(height: 8),
          TextField(controller: passCtl, obscureText: hide, decoration: InputDecoration(
            labelText: 'Password',
            suffixIcon: IconButton(icon: Icon(hide ? Icons.visibility : Icons.visibility_off, size: 18),
                onPressed: () => setD(() => hide = !hide)))),
          const SizedBox(height: 6),
          const Text('Tip: TP-Link new models only ask a password.',
              style: TextStyle(fontSize: 11, color: kText2)),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Login')),
        ],
      )),
    );
    if (ok != true || !mounted) return;
    await prefs.setString('user_$host', userCtl.text);
    await prefs.setString('lastRouter', host);
    if (!mounted) return;
    Navigator.push(context, MaterialPageRoute(builder: (_) => RouterPage(
      host: host, vendor: _vendor, user: userCtl.text, pass: passCtl.text, phoneIp: _phoneIp)));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Row(children: [
          Image.asset('assets/logo.png', width: 34, height: 34),
          const SizedBox(width: 10),
          const Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('NexMAC', style: TextStyle(fontWeight: FontWeight.w800, letterSpacing: 1.5, color: kCyan, fontSize: 19)),
            Text('by WSNex', style: TextStyle(fontSize: 10, color: kText2, letterSpacing: 1)),
          ]),
        ]),
        actions: [IconButton(icon: const Icon(Icons.info_outline), onPressed: () => showAbout(context))],
      ),
      body: ListView(padding: const EdgeInsets.fromLTRB(14, 4, 14, 14), children: [
        _card(Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('THIS PHONE', style: TextStyle(fontSize: 11, color: kText2, letterSpacing: 1.2)),
          const SizedBox(height: 2),
          Text('IP: $_phoneIp', style: const TextStyle(fontSize: 15)),
          const Text('After login you will see every device: WiFi (2.4G/5G) and Ethernet (LAN cable), with MAC, IP and type.',
              style: TextStyle(fontSize: 11, color: kText2)),
        ])),
        const SizedBox(height: 8),
        _card(Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('ROUTER / ONT', style: TextStyle(fontSize: 11, color: kText2, letterSpacing: 1.2)),
          const SizedBox(height: 6),
          Row(children: [
            Expanded(child: TextField(controller: _ipCtl, keyboardType: TextInputType.url,
                decoration: const InputDecoration(labelText: 'Router IP'))),
            const SizedBox(width: 8),
            OutlinedButton.icon(onPressed: _busy ? null : _detect,
                icon: _busy ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2))
                    : const Icon(Icons.radar, size: 18),
                label: const Text('Detect')),
          ]),
          const SizedBox(height: 8),
          DropdownButtonFormField<Vendor>(
            value: _vendor,
            decoration: const InputDecoration(labelText: 'Device brand'),
            items: Vendor.values.map((v) => DropdownMenuItem(value: v, child: Text(vendors[v]!.name))).toList(),
            onChanged: (v) => setState(() => _vendor = v ?? Vendor.auto),
          ),
          if (_status.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 6),
              child: Text(_status, style: const TextStyle(fontSize: 12, color: kCyan))),
          const SizedBox(height: 10),
          SizedBox(width: double.infinity, child: FilledButton.icon(
            onPressed: _connect, icon: const Icon(Icons.login), label: const Text('Connect & Login'))),
        ])),
        const SizedBox(height: 8),
        _card(const Text(
          'How it works: login → app reads connected devices from the router → tick devices or add MAC manually → Apply Whitelist. '
          'Only whitelisted devices will be able to connect, so keep your own phone in the list.',
          style: TextStyle(fontSize: 12, color: kText2, height: 1.35))),
      ]),
    );
  }
}

Widget _card(Widget child) => Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: kCard,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: kCyan.withOpacity(0.18)),
      ),
      child: child,
    );

void showAbout(BuildContext context) {
  showAboutDialog(
    context: context,
    applicationName: 'NexMAC',
    applicationVersion: '1.2.0',
    applicationLegalese: 'Developed by WSNex',
    applicationIcon: Image.asset('assets/logo.png', width: 56, height: 56),
    children: const [Padding(padding: EdgeInsets.only(top: 8),
        child: Text('WiFi MAC whitelist manager for Huawei, ZTE, TP-Link and Tenda devices.'))],
  );
}
