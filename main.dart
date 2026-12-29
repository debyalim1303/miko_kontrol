import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

void main() => runApp(const MikoApp());

class MikoApp extends StatelessWidget {
  const MikoApp({super.key});
  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'Miko Kontrol',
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
  final ipCtrl = TextEditingController(text: '103.76.109.143');
  final portCtrl = TextEditingController(text: '88');
  final userCtrl = TextEditingController(text: 'kontrol');
  final passCtrl = TextEditingController();
  final searchCtrl = TextEditingController();
  final modemPortCtrl = TextEditingController(text: '80');

  bool loading = false;
  bool showActive = false;
  bool showInactive = false;
  String status = 'Isi password lalu tekan CONNECT';
  Map<String, dynamic>? resource;
  List<dynamic> active = [];
  List<dynamic> secrets = [];
  Map<String, int> putusCount = {};
  String? remoteId;
  String? remoteUser;
  Timer? remoteTimer;

  String get host => ipCtrl.text.trim().split(':').first;
  int get port => int.tryParse(portCtrl.text.trim()) ?? 88;

  Future<dynamic> api(String method, String path, [Map<String, dynamic>? body]) async {
    final client = HttpClient();
    client.connectionTimeout = const Duration(seconds: 10);
    final uri = Uri.parse('http://$host:$port/rest/$path');
    final req = await client.openUrl(method, uri);
    final auth = base64Encode(utf8.encode('${userCtrl.text.trim()}:${passCtrl.text}'));
    req.headers.set(HttpHeaders.authorizationHeader, 'Basic $auth');
    req.headers.contentType = ContentType.json;
        if (body != null) {
      final bytes = utf8.encode(jsonEncode(body));
      req.contentLength = bytes.length;
      req.add(bytes);
    }
    final res = await req.close();
    final text = await res.transform(utf8.decoder).join();
    client.close();
    if (res.statusCode >= 400) throw Exception('Error ${res.statusCode}: $text');
    if (text.isEmpty) return null;
    return jsonDecode(text);
  }

  Future<void> connect() async {
    setState(() { loading = true; status = 'Mengambil data MikroTik...'; });
    try {
      final r = await api('GET', 'system/resource');
      final a = await api('GET', 'ppp/active');
      final s = await api('GET', 'ppp/secret');
      Map<String, int> counts = {};
      try {
        final logs = await api('GET', 'log?.proplist=time,topics,message');
        if (logs is List) {
          for (final l in logs) {
            final msg = (l['message'] ?? '').toString().toLowerCase();
            if (msg.contains('disconnected') || msg.contains('terminating')) {
              for (final c in (s as List)) {
                final name = (c['name'] ?? '').toString();
                if (name.isNotEmpty && msg.contains(name.toLowerCase())) {
                  counts[name] = (counts[name] ?? 0) + 1;
                }
              }
            }
          }
        }
      } catch (_) {}
      setState(() {
        resource = r;
        active = a is List ? a : [];
        secrets = s is List ? s : [];
        putusCount = counts;
        status = 'Terhubung ke MikroTik';
      });
    } catch (e) {
      setState(() => status = 'Gagal: $e');
    }
    setState(() => loading = false);
  }

  List<dynamic> get inactive {
    final activeNames = active.map((e) => e['name'].toString()).toSet();
    return secrets.where((e) =>
        e['disabled'] != 'true' && !activeNames.contains(e['name'].toString())).toList();
  }

  bool cocok(String name) =>
      name.toLowerCase().contains(searchCtrl.text.trim().toLowerCase());

  Future<void> hapusRemote() async {
    remoteTimer?.cancel();
    if (remoteId != null) {
      try { await api('DELETE', 'ip/firewall/nat/$remoteId'); } catch (_) {}
    }
    setState(() { remoteId = null; remoteUser = null; });
  }

  Future<void> remoteModem(dynamic pelanggan) async {
    await hapusRemote();
    setState(() => loading = true);
    try {
      final hasil = await api('PUT', 'ip/firewall/nat', {
        'chain': 'dstnat',
        'action': 'dst-nat',
        'protocol': 'tcp',
        'dst-address': host,
        'dst-port': '18080',
        'to-addresses': pelanggan['address'].toString(),
        'to-ports': modemPortCtrl.text.trim(),
        'comment': 'MIKO-REMOTE-${pelanggan['name']}',
      });
      setState(() {
        remoteId = hasil['.id'].toString();
        remoteUser = pelanggan['name'].toString();
        status = 'Remote aktif: $remoteUser';
      });
      remoteTimer = Timer(const Duration(minutes: 10), hapusRemote);
      await launchUrl(Uri.parse('http://$host:18080'),
          mode: LaunchMode.externalApplication);
    } catch (e) {
      setState(() => status = 'Gagal remote: $e');
    }
    setState(() => loading = false);
  }

  String gb(dynamic bytes) {
    final v = double.tryParse(bytes.toString()) ?? 0;
    return (v / 1000000000).toStringAsFixed(1);
  }

  Widget headerKlik(String judul, int jumlah, Color warna, bool terbuka, VoidCallback onTap) {
    return Card(
      child: ListTile(
        leading: Icon(Icons.circle, color: warna, size: 16),
        title: Text('$judul ($jumlah)',
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: warna)),
        trailing: Icon(terbuka ? Icons.expand_less : Icons.expand_more),
        onTap: onTap,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cpu = resource?['cpu-load'] ?? '-';
    final ramPersen = resource == null ? 0.0 :
        1 - (double.parse(resource!['free-memory']) / double.parse(resource!['total-memory']));
    final lagiCari = searchCtrl.text.trim().isNotEmpty;
    return Scaffold(
      appBar: AppBar(title: const Text('Miko Kontrol')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(status, style: const TextStyle(fontWeight: FontWeight.bold)),
          const SizedBox(height: 12),
          Row(children: [
            Expanded(flex: 3, child: TextField(controller: ipCtrl,
              decoration: const InputDecoration(labelText: 'IP MikroTik', border: OutlineInputBorder()))),
            const SizedBox(width: 8),
            Expanded(child: TextField(controller: portCtrl, keyboardType: TextInputType.number,
              decoration: const InputDecoration(labelText: 'Port', border: OutlineInputBorder()))),
          ]),
          const SizedBox(height: 10),
          Row(children: [
            Expanded(child: TextField(controller: userCtrl,
              decoration: const InputDecoration(labelText: 'Username', border: OutlineInputBorder()))),
            const SizedBox(width: 8),
            Expanded(child: TextField(controller: passCtrl, obscureText: true,
              decoration: const InputDecoration(labelText: 'Password', border: OutlineInputBorder()))),
          ]),
          const SizedBox(height: 12),
          FilledButton(onPressed: loading ? null : connect,
              child: Text(loading ? 'Loading...' : 'CONNECT / REFRESH')),
          if (resource != null) ...[
            const SizedBox(height: 16),
            Card(child: Padding(padding: const EdgeInsets.all(16), child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('CPU: $cpu%', style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
                LinearProgressIndicator(value: (double.tryParse(cpu.toString()) ?? 0) / 100),
                const SizedBox(height: 12),
                Text('RAM terpakai: ${(ramPersen * 100).toStringAsFixed(0)}%  '
                    '(bebas ${gb(resource!['free-memory'])} GB dari ${gb(resource!['total-memory'])} GB)'),
                LinearProgressIndicator(value: ramPersen),
                const SizedBox(height: 8),
                Text('Uptime: ${resource!['uptime']}   Versi: ${resource!['version']}'),
              ],
            ))),
            if (remoteId != null)
              Card(color: Colors.orange.shade100, child: ListTile(
                title: Text('Remote aktif: $remoteUser'),
                subtitle: const Text('NAT otomatis terhapus dalam 10 menit'),
                trailing: FilledButton(onPressed: hapusRemote, child: const Text('Selesai Remote')),
              )),
            const SizedBox(height: 12),
            Row(children: [
              Expanded(flex: 3, child: TextField(controller: searchCtrl,
                onChanged: (_) => setState(() {}),
                decoration: const InputDecoration(labelText: 'Cari pelanggan', border: OutlineInputBorder()))),
              const SizedBox(width: 8),
              Expanded(child: TextField(controller: modemPortCtrl, keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: 'Port modem', border: OutlineInputBorder()))),
            ]),
            const SizedBox(height: 12),
            headerKlik('PPPoE Aktif', active.length, Colors.green, showActive || lagiCari,
                () => setState(() => showActive = !showActive)),
            if (showActive || lagiCari)
              ...active.where((e) => cocok(e['name'].toString())).map((e) => Card(child: ListTile(
                    leading: const Icon(Icons.circle, color: Colors.green, size: 14),
                    title: Text(e['name'].toString()),
                    subtitle: Text('IP ${e['address']}  •  online ${e['uptime']}\n'
                        'Putus di log: ${putusCount[e['name']] ?? 0} kali'),
                    trailing: FilledButton(
                      onPressed: loading ? null : () => remoteModem(e),
                      child: const Text('Remote')),
                  ))),
            headerKlik('PPPoE Nonaktif', inactive.length, Colors.red, showInactive || lagiCari,
                () => setState(() => showInactive = !showInactive)),
            if (showInactive || lagiCari)
              ...inactive.where((e) => cocok(e['name'].toString())).map((e) => Card(child: ListTile(
                    leading: const Icon(Icons.circle, color: Colors.red, size: 14),
                    title: Text(e['name'].toString()),
                    subtitle: Text('Putus di log: ${putusCount[e['name']] ?? 0} kali'),
                  ))),
          ],
        ],
      ),
    );
  }
}
