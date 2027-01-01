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

    void kirim(List
