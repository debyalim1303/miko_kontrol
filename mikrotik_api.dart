import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';
import 'mikrotik_api.dart';

void main() => runApp(const MikoApp());

class MikoApp extends StatelessWidget {
  const MikoApp({super.key});
  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Miko Kontrol',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(colorSchemeSeed: Colors.teal, useMaterial3: true),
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
  final hostC = TextEditingController();
  final portC = TextEditingController(text: '8728');
  final userC = TextEditingController(text: 'admin');
  final passC = TextEditingController();
  String mode = 'api';
  bool loading = false;
  bool showPass = false;
  String status = 'Belum connect';
  String judul = 'Dashboard';
  List<Map<String, String>> data = [];

  @override
  void initState() {
    super.initState();
    _loadPrefs();
  }

  Future<void> _loadPrefs() async {
    final p = await SharedPreferences.getInstance();
    setState(() {
      hostC.text = p.getString('host') ?? '';
      portC.text = p.getString('port') ?? '8728';
      userC.text = p.getString('user') ?? 'admin';
      passC.text = p.getString('pass') ?? '';
      mode = p.getString('mode') ?? 'api';
    });
  }

  Future<void> _savePrefs() async {
    final p = await SharedPreferences.getInstance();
    await p.setString('host', hostC.text.trim());
    await p.setString('port', portC.text.trim());
    await p.setString('user', userC.text.trim());
    await p.setString('pass', passC.text);
    await p.setString('mode', mode);
  }

  int get _port => int.tryParse(portC.text.trim()) ?? 8728;

  Future<List<Map<String, String>>> _ambil(String path) async {
    if (mode == 'api') {
      final api = MikrotikApi(
          hostC.text.trim(), _port, userC.text.trim(), passC.text);
      try {
        await api.connect();
        return await api.command('/$path/print');
      } finally {
        api.close();
      }
    }
    return _ambilRest(path);
  }

  Future<List<Map<String, String>>> _ambilRest(String path) async {
    final scheme = _port == 443 ? 'https' : 'http';
    final uri =
        Uri.parse('$scheme://${hostC.text.trim()}:$_port/rest/$path');
    final client = HttpClient()
      ..badCertificateCallback = (c, h, p) => true
      ..connectionTimeout = const Duration(seconds: 10);
    try {
      final req = await client.getUrl(uri);
      final auth =
          base64Encode(utf8.encode('${userC.text.trim()}:${passC.text}'));
      req.headers.set(HttpHeaders.authorizationHeader, 'Basic $auth');
      final res = await req.close().timeout(const Duration(seconds: 15));
      final body = await res.transform(utf8.decoder).join();
      if (res.statusCode < 200 || res.statusCode >= 300) {
        throw Exception('HTTP ${res.statusCode}: $body');
      }
      final json = jsonDecode(body);
      if (json is Map) {
        return [json.map((k, v) => MapEntry('$k', '$v'))];
      }
      if (json is List) {
        return json
            .whereType<Map>()
            .map((e) => e.map((k, v) => MapEntry('$k', '$v')))
            .toList();
      }
      return [];
    } finally {
      client.close(force: true);
    }
  }

  Future<void> _muat(String path, String nama) async {
    if (hostC.text.trim().isEmpty) {
      setState(() => status = 'Isi host/IP dulu');
      return;
    }
    setState(() {
      loading = true;
      judul = nama;
      status = 'Menghubungi ${hostC.text.trim()}...';
    });
    await _savePrefs();
    try {
      final hasil = await _ambil(path);
      setState(() {
        data = hasil;
        status = 'Connect OK, ${hasil.length} data';
      });
    } catch (e) {
      setState(() {
        data = [];
        status = 'Gagal: $e';
      });
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }
  
  Future<void> _bukaWebfig() async {
    final scheme = mode == 'rest' && _port == 443 ? 'https' : 'http';
    final portWeb = mode == 'rest' ? _port : 80;
    final uri = Uri.parse('$scheme://${hostC.text.trim()}:$portWeb');
    if (!await launchUrl(uri, mode: LaunchMode.externalApplication)) {
      setState(() => status = 'Gagal buka WebFig');
    }
  }

  Widget _menu(String label, IconData icon, String path) {
    return Padding(
      padding: const EdgeInsets.only(right: 6),
      child: ActionChip(
        avatar: Icon(icon, size: 18),
        label: Text(label),
        onPressed: loading ? null : () => _muat(path, label),
      ),
    );
  }

  Widget _field(TextEditingController c, String label,
      {bool pass = false, TextInputType? kb}) {
    return TextField(
      controller: c,
      keyboardType: kb,
      obscureText: pass && !showPass,
      decoration: InputDecoration(
        labelText: label,
        border: const OutlineInputBorder(),
        suffixIcon: pass
            ? IconButton(
                icon: Icon(
                    showPass ? Icons.visibility_off : Icons.visibility),
                onPressed: () => setState(() => showPass = !showPass),
              )
            : null,
      ),
    );
  }

  String _judulBaris(Map<String, String> row, int i) {
    return row['name'] ??
        row['identity'] ??
        row['user'] ??
        row['address'] ??
        row['board-name'] ??
        'Data ${i + 1}';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Miko Kontrol'),
        actions: [
          IconButton(
            icon: const Icon(Icons.open_in_browser),
            tooltip: 'Buka WebFig',
            onPressed: _bukaWebfig,
          ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              children: [
                Row(children: [
                  Expanded(flex: 3, child: _field(hostC, 'Host / IP')),
                  const SizedBox(width: 8),
                  Expanded(
                      child: _field(portC, 'Port',
                          kb: TextInputType.number)),
                ]),
                const SizedBox(height: 8),
                Row(children: [
                  Expanded(child: _field(userC, 'User')),
                  const SizedBox(width: 8),
                  Expanded(child: _field(passC, 'Password', pass: true)),
                ]),
                const SizedBox(height: 8),
                Row(children: [
                  Expanded(
                    child: SegmentedButton<String>(
                      segments: const [
                        ButtonSegment(value: 'api', label: Text('v6 API')),
                        ButtonSegment(
                            value: 'rest', label: Text('v7 REST')),
                      ],
                      selected: {mode},
                      onSelectionChanged: (s) {
                        setState(() {
                          mode = s.first;
                          if (mode == 'api' &&
                              (portC.text == '80' ||
                                  portC.text == '443')) {
                            portC.text = '8728';
                          }
                          if (mode == 'rest' && portC.text == '8728') {
                            portC.text = '80';
                          }
                        });
                      },
                    ),
                  ),
                  const SizedBox(width: 8),
                  FilledButton.icon(
                    onPressed: loading
                        ? null
                        : () => _muat('system/resource', 'Dashboard'),
                    icon: const Icon(Icons.power),
                    label: const Text('Connect'),
                  ),
                ]),
                const SizedBox(height: 8),
                Align(
                    alignment: Alignment.centerLeft, child: Text(status)),
                const SizedBox(height: 8),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(children: [
                    _menu('Resource', Icons.memory, 'system/resource'),
                    _menu('Identity', Icons.badge, 'system/identity'),
                    _menu('Interface', Icons.lan, 'interface'),
                    _menu('Hotspot', Icons.wifi, 'ip/hotspot/active'),
                    _menu('PPP', Icons.vpn_key, 'ppp/active'),
                    _menu('DHCP', Icons.devices, 'ip/dhcp-server/lease'),
                    _menu('IP', Icons.language, 'ip/address'),
                    _menu('Route', Icons.route, 'ip/route'),
                  ]),
                ),
              ],
            ),
          ),
          const Divider(height: 1),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text(judul,
                  style: Theme.of(context).textTheme.titleMedium),
            ),
          ),
          Expanded(
            child: loading
                ? const Center(child: CircularProgressIndicator())
                : data.isEmpty
                    ? const Center(child: Text('Belum ada data'))
                    : ListView.builder(
                        padding: const EdgeInsets.all(12),
                        itemCount: data.length,
                        itemBuilder: (context, i) {
                          final row = data[i];
                          final keys = row.keys.toList()..sort();
                          return Card(
                            child: ExpansionTile(
                              title: Text(_judulBaris(row, i)),
                              subtitle: Text(row['uptime'] ??
                                  row['version'] ??
                                  row['running'] ??
                                  row['mac-address'] ??
                                  ''),
                              initiallyExpanded: data.length == 1,
                              children: [
                                for (final k in keys)
                                  ListTile(
                                    dense: true,
                                    title: Text(k),
                                    subtitle: Text(row[k] ?? ''),
                                  ),
                              ],
                            ),
                          );
                        },
                      ),
          ),
        ],
      ),
    );
  }
}
