import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:shared_preferences/shared_preferences.dart';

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
  final ipCtrl = TextEditingController();
  final portCtrl = TextEditingController();
  final userCtrl = TextEditingController();
  final passCtrl = TextEditingController();
  final searchCtrl = TextEditingController();
  final modemPortCtrl = TextEditingController(text: '80');

  List<Map<String, String>> servers = [];
  int selected = 0;
  String versi = '7';

  bool loading = false;
  bool showActive = false;
  bool showInactive = false;
  String status = 'Tambah MikroTik dulu';
  Map<String, dynamic>? resource;
  List<dynamic> active = [];
  List<dynamic> secrets = [];
  Map<String, int> putusCount = {};
  String? remoteId;
  String? remoteUser;
  Timer? remoteTimer;

  String get host => ipCtrl.text.trim().split(':').first;
  int get port => int.tryParse(portCtrl.text.trim()) ?? (versi == '6' ? 8728 : 88);

  @override
  void initState() {
    super.initState();
    loadServers();
  }

  Future<void> loadServers() async {
    final prefs = await SharedPreferences.getInstance();
    final saved = prefs.getString('servers');
    if (saved != null) {
      final list = jsonDecode(saved) as List;
      servers = list.map((e) => Map<String, String>.from(e)).toList();
    }
    if (servers.isNotEmpty) {
      pilihServer(0, autoConnect: false);
    } else {
      setState(() => status = 'Belum ada MikroTik, tap Tambah MikroTik');
    }
  }

  Future<void> persistServers() async {
    final prefs = await SharedPreferences.getInstance();
    final yangDisimpan = servers.where((e) => e['saved'] != '0').toList();
    await prefs.setString('servers', jsonEncode(yangDisimpan));
  }

  Future<void> saveServers() async {
    if (servers.isEmpty) return;
    final p = ipCtrl.text.trim().split(':');
    if (p.length > 1) {
      ipCtrl.text = p[0];
      portCtrl.text = p[1];
    }
    servers[selected] = {
      'name': servers[selected]['name'] ?? 'MikroTik',
      'ip': ipCtrl.text.trim(),
      'port': portCtrl.text.trim(),
      'user': userCtrl.text.trim(),
      'pass': passCtrl.text,
      'versi': versi,
      'remote': servers[selected]['remote'] ?? '',
      'saved': servers[selected]['saved'] ?? '1',
    };
    await persistServers();
  }

  void pilihServer(int i, {bool autoConnect = true}) {
    if (servers.isEmpty) return;
    setState(() {
      selected = i;
      versi = servers[i]['versi'] ?? '7';
      final ip = servers[i]['ip'] ?? '';
      final prt = servers[i]['port'] ?? (versi == '6' ? '8728' : '88');
      ipCtrl.text = ip.isEmpty ? '' : '$ip:$prt';
      portCtrl.text = prt;
      userCtrl.text = servers[i]['user'] ?? '';
      passCtrl.text = servers[i]['pass'] ?? '';
      resource = null;
      active = [];
      secrets = [];
      showActive = false;
      showInactive = false;
      status = ip.isEmpty
          ? 'Isi IP, port, username, password ${servers[i]['name']} lalu CONNECT'
          : 'MikroTik ${servers[i]['name']} (v$versi)';
    });
    if (autoConnect && ipCtrl.text.isNotEmpty && passCtrl.text.isNotEmpty) {
      connect();
    }
  }

  Future<void> tambahMikrotik() async {
    final nama = TextEditingController();
    final ip = TextEditingController();
    final portBaru = TextEditingController(text: '88');
    final user = TextEditingController(text: 'kontrol');
    final pass = TextEditingController();
    final remote = TextEditingController();
    String versiBaru = '7';
    final hasil = await showDialog<String>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialog) => AlertDialog(
          title: const Text('Tambah MikroTik'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: nama,
                  decoration: const InputDecoration(
                      labelText: 'Login Via (nama MikroTik)'),
                ),
                TextField(
                  controller: ip,
                  decoration: const InputDecoration(
                    labelText: 'IP Address port',
                    hintText: '103.76.109.143:18091',
                  ),
                ),
                DropdownButtonFormField<String>(
                  value: versiBaru,
                  decoration:
                      const InputDecoration(labelText: 'Versi MikroTik'),
                  items: const [
                    DropdownMenuItem(value: '7', child: Text('v7 (REST)')),
                    DropdownMenuItem(
                        value: '6', child: Text('v6 (API lama)')),
                  ],
                  onChanged: (v) {
                    setDialog(() {
                      versiBaru = v ?? '7';
                      if (!ip.text.contains(':')) {
                        portBaru.text = versiBaru == '6' ? '8728' : '88';
                      }
                    });
                  },
                ),
                TextField(
                  controller: user,
                  decoration: const InputDecoration(labelText: 'User'),
                ),
                TextField(
                  controller: pass,
                  obscureText: true,
                  decoration: const InputDecoration(labelText: 'Password'),
                ),
                TextField(
                  controller: remote,
                  decoration: const InputDecoration(
                    labelText: 'IP Remote Pelanggan',
                    hintText: '103.76.109.143:18080',
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Batal')),
            FilledButton(
              onPressed: () => Navigator.pop(context, 'simpan'),
              child: const Text('LOGIN DAN SIMPAN'),
            ),
          ],
        ),
      ),
    );
    if (hasil == null || nama.text.trim().isEmpty) return;
    final q = ip.text.trim().split(':');
    if (q.length > 1) {
      ip.text = q[0];
      portBaru.text = q[1];
    }
    servers.add({
      'name': nama.text.trim(),
      'ip': ip.text.trim(),
      'port': portBaru.text.trim(),
      'user': user.text.trim(),
      'pass': pass.text,
      'versi': versiBaru,
      'remote': remote.text.trim(),
      'saved': '1',
    });
    pilihServer(servers.length - 1, autoConnect: false);
    await saveServers();
    connect();
  }

  Future<dynamic> api(String method, String path,
      [Map<String, dynamic>? body]) async {
    if (versi == '6') return apiLama(method, path, body);
    final client = HttpClient();
    client.connectionTimeout = const Duration(seconds: 10);
    try {
      final uri = Uri.parse('http://$host:$port/rest/$path');
      final req = await client.openUrl(method, uri);
      final auth =
          base64Encode(utf8.encode('${userCtrl.text.trim()}:${passCtrl.text}'));
      req.headers.set(HttpHeaders.authorizationHeader, 'Basic $auth');
      req.headers.contentType = ContentType.json;
      if (body != null) {
        final bytes = utf8.encode(jsonEncode(body));
        req.contentLength = bytes.length;
        req.add(bytes);
      }
      final res = await req.close();
      final text = await res.transform(utf8.decoder).join();
      if (res.statusCode >= 400) {
        throw Exception('Error ${res.statusCode}: $text');
      }
      if (text.isEmpty) return null;
      return jsonDecode(text);
    } finally {
      client.close();
    }
  }

  Future<dynamic> apiLama(String method, String path,
      [Map<String, dynamic>? body]) async {
    final socket =
        await Socket.connect(host, port, timeout: const Duration(seconds: 10));
    final masuk = <int>[];
    final penunggu = <Completer<void>>[];
    socket.listen((data) {
      masuk.addAll(data);
      for (final c in penunggu) {
        if (!c.isCompleted) c.complete();
      }
      penunggu.clear();
    });
    Future<int> bacaByte() async {
      while (masuk.isEmpty) {
        final c = Completer<void>();
        penunggu.add(c);
        await c.future.timeout(const Duration(seconds: 10));
      }
      return masuk.removeAt(0);
    }

    Future<String> bacaKata() async {
      var len = await bacaByte();
      if ((len & 0x80) == 0) {
      } else if ((len & 0xC0) == 0x80) {
        len = ((len & 0x3F) << 8) + await bacaByte();
      } else if ((len & 0xE0) == 0xC0) {
        len =
            ((len & 0x1F) << 16) + (await bacaByte() << 8) + await bacaByte();
      } else if ((len & 0xF0) == 0xE0) {
        len = ((len & 0x0F) << 24) +
            (await bacaByte() << 16) +
            (await bacaByte() << 8) +
            await bacaByte();
      } else {
        len = (await bacaByte() << 24) +
            (await bacaByte() << 16) +
            (await bacaByte() << 8) +
            await bacaByte();
      }
      final bytes = <int>[];
      for (var i = 0; i < len; i++) {
        bytes.add(await bacaByte());
      }
      return utf8.decode(bytes);
    }

    void kirimKata(String kata) {
      final bytes = utf8.encode(kata);
      final len = bytes.length;
      if (len < 0x80) {
        socket.add([len]);
      } else if (len < 0x4000) {
        socket.add([(len >> 8) | 0x80, len & 0xFF]);
      } else if (len < 0x200000) {
        socket.add([(len >> 16) | 0xC0, (len >> 8) & 0xFF, len & 0xFF]);
      } else {
        socket.add([
          (len >> 24) | 0xE0,
          (len >> 16) & 0xFF,
          (len >> 8) & 0xFF,
          len & 0xFF
        ]);
      }
      socket.add(bytes);
    }

    void kirim(List<String> kata) {
      for (final k in kata) {
        kirimKata(k);
      }
      kirimKata('');
    }

    Future<List<Map<String, String>>> perintah(List<String> kata) async {
      kirim(kata);
      final hasil = <Map<String, String>>[];
      while (true) {
        final baris = <String>[];
        var kata1 = await bacaKata();
        while (kata1.isNotEmpty) {
          baris.add(kata1);
          kata1 = await bacaKata();
        }
        if (baris.isEmpty) continue;
        final peta = <String, String>{};
        for (final b in baris.skip(1)) {
          final i = b.indexOf('=', 1);
          if (i > 0) peta[b.substring(1, i)] = b.substring(i + 1);
        }
        if (baris.first == '!re') hasil.add(peta);
        if (baris.first == '!trap') {
          throw Exception(peta['message'] ?? 'API error');
        }
        if (baris.first == '!done') {
          if (peta.isNotEmpty) hasil.add(peta);
          return hasil;
        }
      }
    }

    try {
      await perintah([
        '/login',
        '=name=${userCtrl.text.trim()}',
        '=password=${passCtrl.text}'
      ]);
      final bersih = path.split('?').first;
      final query = path.contains('?') ? path.split('?').last : '';
      if (method == 'GET') {
        final kata = ['/$bersih/print'];
        if (query.startsWith('.proplist=')) kata.add('=$query');
        final hasil = await perintah(kata);
        if (bersih == 'system/resource') {
          return hasil.isEmpty ? {} : hasil.first;
        }
        return hasil;
      }
      if (method == 'PUT') {
        final kata = ['/$bersih/add'];
        body?.forEach((k, v) => kata.add('=$k=$v'));
        final hasil = await perintah(kata);
        return {'.id': hasil.isEmpty ? '' : (hasil.first['ret'] ?? '')};
      }
      if (method == 'DELETE') {
        final potong = bersih.split('/');
        final id = potong.removeLast();
        await perintah(['/${potong.join('/')}/remove', '=.id=$id']);
        return null;
      }
      throw Exception('Method $method tidak didukung API lama');
    } finally {
      socket.destroy();
    }
  }

  Future<void> connect() async {
    if (servers.isEmpty) {
      setState(() => status = 'Tambah MikroTik dulu');
      return;
    }
    await saveServers();
    setState(() {
      loading = true;
      status = 'Mengambil data ${servers[selected]['name']} (v$versi)...';
    });
    try {
      final r = await api('GET', 'system/resource');
      final a = await api('GET', 'ppp/active');
      final s = await api('GET', 'ppp/secret');
      Map<String, int> counts = {};
      try {
        final logs = await api('GET', 'log?.proplist=time,topics,message');
        if (logs is List && s is List) {
          for (final l in logs) {
            final msg = (l['message'] ?? '').toString().toLowerCase();
            if (msg.contains('disconnected') || msg.contains('terminating')) {
              for (final c in s) {
                final name = (c['name'] ?? '').toString();
                if (name.isNotEmpty && msg.contains(name.toLowerCase())) {
                  counts[name] = (counts[name] ?? 0) + 1;
                }
              }
            }
          }
        }
      } catch (_) {}
      if (a is List) {
        a.sort((x, y) =>
            (counts[y['name']] ?? 0).compareTo(counts[x['name']] ?? 0));
      }
      if (s is List) {
        s.sort((x, y) =>
            (counts[y['name']] ?? 0).compareTo(counts[x['name']] ?? 0));
      }
      setState(() {
        resource = r is Map ? Map<String, dynamic>.from(r) : null;
        active = a is List ? a : [];
        secrets = s is List ? s : [];
        putusCount = counts;
        status = 'Terhubung ke ${servers[selected]['name']} (v$versi)';
      });
    } catch (e) {
      setState(() => status = 'Gagal: $e');
    }
    setState(() => loading = false);
  }

  List<dynamic> get inactive {
    final activeNames = active.map((e) => e['name'].toString()).toSet();
    return secrets.where((e) {
      final disabled = e['disabled'] == 'true' || e['disabled'] == 'yes';
      return !disabled && !activeNames.contains(e['name'].toString());
    }).toList();
  }

  bool cocok(String name) =>
      name.toLowerCase().contains(searchCtrl.text.trim().toLowerCase());

  Future<void> hapusRemote() async {
    remoteTimer?.cancel();
    if (remoteId != null) {
      try {
        await api('DELETE', 'ip/firewall/nat/$remoteId');
      } catch (_) {}
    }
    setState(() {
      remoteId = null;
      remoteUser = null;
    });
  }

  Future<void> remoteModem(dynamic pelanggan) async {
    setState(() => loading = true);
    await hapusRemote();
    try {
      final rules = await api('GET', 'ip/firewall/nat');
      if (rules is List) {
        for (final r in rules) {
          if ((r['comment'] ?? '').toString().startsWith('MIKO-REMOTE')) {
            try {
              await api('DELETE', 'ip/firewall/nat/${r['.id']}');
            } catch (_) {}
          }
        }
      }
    } catch (_) {}
    final remotePelanggan =
        servers.isEmpty ? '' : (servers[selected]['remote'] ?? '');
    final portRemote =
        remotePelanggan.contains(':') ? remotePelanggan.split(':').last : '18080';
    final hostRemote = remotePelanggan.contains(':')
        ? remotePelanggan.split(':').first
        : host;
    try {
      final hasil = await api('PUT', 'ip/firewall/nat', {
        'chain': 'dstnat',
        'action': 'dst-nat',
        'protocol': 'tcp',
        'dst-port': portRemote,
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
      await launchUrl(Uri.parse('http://$hostRemote:$portRemote'),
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

  Widget headerKlik(
      String judul, int jumlah, Color warna, bool terbuka, VoidCallback onTap) {
    return Card(
      child: ListTile(
        leading: Icon(Icons.circle, color: warna, size: 16),
        title: Text('$judul ($jumlah)',
            style: TextStyle(
                fontSize: 18, fontWeight: FontWeight.bold, color: warna)),
        trailing: Icon(terbuka ? Icons.expand_less : Icons.expand_more),
        onTap: onTap,
      ),
    );
  }

  Future<void> hapusMikrotik() async {
    if (servers.isEmpty) return;
    final nama = servers[selected]['name'] ?? 'MikroTik ini';
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Hapus MikroTik?'),
        content: Text('Hapus $nama dari daftar?'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: const Text('Batal')),
          FilledButton(
              onPressed: () => Navigator.pop(c, true),
              child: const Text('Hapus')),
        ],
      ),
    );
    if (ok != true) return;
    setState(() {
      servers.removeAt(selected);
      if (selected >= servers.length) {
        selected = servers.isEmpty ? 0 : servers.length - 1;
      }
      resource = null;
      active = [];
      secrets = [];
    });
    await persistServers();
    if (servers.isNotEmpty) {
      pilihServer(selected, autoConnect: false);
    } else {
      ipCtrl.clear();
      portCtrl.clear();
      userCtrl.clear();
      passCtrl.clear();
      setState(() => status = 'Belum ada MikroTik, tap Tambah MikroTik');
    }
  }

  @override
  Widget build(BuildContext context) {
    final cpu = resource?['cpu-load'] ?? '-';
    final freeMem = double.tryParse('${resource?['free-memory']}') ?? 0;
    final totalMem = double.tryParse('${resource?['total-memory']}') ?? 0;
    final ramPersen = totalMem == 0 ? 0.0 : 1 - (freeMem / totalMem);
    final lagiCari = searchCtrl.text.trim().isNotEmpty;
    return Scaffold(
      appBar: AppBar(title: const Text('Miko Kontrol')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Wrap(
            spacing: 8,
            children: [
              for (int i = 0; i < servers.length; i++)
                ChoiceChip(
                  label: Text(
                      '${servers[i]['name']} (v${servers[i]['versi'] ?? '7'})'),
                  selected: selected == i,
                  onSelected: (_) async {
                    await saveServers();
                    pilihServer(i);
                  },
                ),
            ],
          ),
          const SizedBox(height: 8),
          Row(children: [
            Expanded(
                child: OutlinedButton.icon(
                    onPressed: tambahMikrotik,
                    icon: const Icon(Icons.add),
                    label: const Text('Tambah MikroTik'))),
            const SizedBox(width: 8),
            Expanded(
                child: OutlinedButton.icon(
                    onPressed: servers.isEmpty ? null : hapusMikrotik,
                    icon: const Icon(Icons.delete),
                    label: const Text('Hapus MikroTik'))),
          ]),
          const SizedBox(height: 12),
          Text(status, style: const TextStyle(fontWeight: FontWeight.bold)),
          const SizedBox(height: 12),
          FilledButton(
              onPressed: loading ? null : connect,
              child: Text(loading ? 'Loading...' : 'CONNECT / REFRESH')),
          if (resource != null) ...[
            const SizedBox(height: 16),
            Card(
                child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('CPU: $cpu%',
                            style: const TextStyle(
                                fontSize: 20, fontWeight: FontWeight.bold)),
                        LinearProgressIndicator(
                            value:
                                (double.tryParse(cpu.toString()) ?? 0) / 100),
                        const SizedBox(height: 12),
                        Text(
                            'RAM terpakai: ${(ramPersen * 100).toStringAsFixed(0)}%  '
                            '(bebas ${gb(resource!['free-memory'])} GB dari ${gb(resource!['total-memory'])} GB)'),
                        LinearProgressIndicator(value: ramPersen),
                        const SizedBox(height: 8),
                        Text(
                            'Uptime: ${resource!['uptime']}   Versi: ${resource!['version']}'),
                      ],
                    ))),
            if (remoteId != null)
              Card(
                  color: Colors.orange.shade100,
                  child: ListTile(
                    title: Text('Remote aktif: $remoteUser'),
                    subtitle:
                        const Text('NAT otomatis terhapus dalam 10 menit'),
                    trailing: FilledButton(
                        onPressed: hapusRemote,
                        child: const Text('Selesai Remote')),
                  )),
            const SizedBox(height: 12),
            Row(children: [
              Expanded(
                  flex: 3,
                  child: TextField(
                      controller: searchCtrl,
                      onChanged: (_) => setState(() {}),
                      decoration: const InputDecoration(
                          labelText: 'Cari pelanggan',
                          border: OutlineInputBorder()))),
              const SizedBox(width: 8),
              Expanded(
                  child: TextField(
                      controller: modemPortCtrl,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                          labelText: 'Port modem',
                          border: OutlineInputBorder()))),
            ]),
            const SizedBox(height: 12),
            headerKlik('PPPoE Aktif', active.length, Colors.green,
                showActive || lagiCari,
                () => setState(() => showActive = !showActive)),
            if (showActive || lagiCari)
              ...active
                  .where((e) => cocok(e['name'].toString()))
                  .map((e) => Card(
                          child: ListTile(
                        leading: const Icon(Icons.circle,
                            color: Colors.green, size: 14),
                        title: Text(e['name'].toString()),
                        subtitle: Text(
                            'IP ${e['address']}  •  online ${e['uptime']}\n'
                            'Putus di log: ${putusCount[e['name']] ?? 0} kali'),
                        trailing: FilledButton(
                            onPressed: loading ? null : () => remoteModem(e),
                            child: const Text('Remote')),
                      ))),
            headerKlik('PPPoE Nonaktif', inactive.length, Colors.red,
                showInactive || lagiCari,
                () => setState(() => showInactive = !showInactive)),
            if (showInactive || lagiCari)
              ...inactive
                  .where((e) => cocok(e['name'].toString()))
                  .map((e) => Card(
                          child: ListTile(
                        leading: const Icon(Icons.circle,
                            color: Colors.red, size: 14),
                        title: Text(e['name'].toString()),
                        subtitle:
                            Text('Putus di log: ${putusCount[e['name']] ?? 0} kali'),
                      ))),
          ],
        ],
      ),
    );
  }
}
