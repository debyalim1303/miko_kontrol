import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:shared_preferences/shared_preferences.dart';
String lamaMati(Map s) {
  final t = '${s['last-logged-out'] ?? ''}'.trim();
  if (t.isEmpty) return 'Mati: belum pernah login';
  const bln = {'jan':1,'feb':2,'mar':3,'apr':4,'may':5,'jun':6,'jul':7,'aug':8,'sep':9,'oct':10,'nov':11,'dec':12};
  DateTime? d = DateTime.tryParse(t.replaceAll('/', '-'));
  if (d == null) {
    final p = t.split(RegExp(r'[/ :]+'));
    if (p.length >= 6) {
      d = DateTime(int.parse(p[2]), bln[p[0].toLowerCase()] ?? 1,
          int.parse(p[1]), int.parse(p[3]), int.parse(p[4]), int.parse(p[5]));
    }
  }
  if (d == null) return 'Mati sejak $t';
  var x = DateTime.now().difference(d).inSeconds;
  if (x < 0) x = 0;
  final w = x ~/ 604800, dd = (x % 604800) ~/ 86400, h = (x % 86400) ~/ 3600, mm = (x % 3600) ~/ 60, ss = x % 60;
  return 'Mati: ${w > 0 ? '${w}w' : ''}${dd > 0 ? '${dd}d' : ''}${h > 0 ? '${h}h' : ''}${mm > 0 ? '${mm}m' : ''}${ss}s';
}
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
  bool loading = false;
  bool showActive = false;
  bool showInactive = false;
  bool? pakaiApiLama;
  String status = 'Pilih MikroTik di atas';
  Map<String, dynamic>? resource;
  List<dynamic> active = [];
  List<dynamic> secrets = [];
  Map<String, int> putusCount = {};
  Map<String, String> redamanMac = {}; // MAC bersih -> "-18.502|1/3/2:1"
  String? remoteId;
  String? remoteUser;
  Timer? remoteTimer;

  String get host => ipCtrl.text.trim().split(':').first;
  int get port => int.tryParse(portCtrl.text.trim()) ?? 88;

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
      if (list.isNotEmpty) {
        servers = list.map((e) => Map<String, String>.from(e)).toList();
      }
    }
    if (servers.isNotEmpty) pilihServer(0, autoConnect: false);
  }

  Future<void> saveServers() async {
    if (servers.isEmpty) return;
    final p = ipCtrl.text.trim().split(':');
    if (p.length > 1) {
      ipCtrl.text = p[0];
      portCtrl.text = p[1];
    }
    servers[selected] = {
      ...servers[selected],
      'name': servers[selected]['name']!,
      'ip': ipCtrl.text.trim(),
      'port': portCtrl.text.trim(),
      'user': userCtrl.text.trim(),
      'pass': passCtrl.text,
      'remote': servers[selected]['remote'] ?? '',
      'saved': servers[selected]['saved'] ?? '1',
      'api': pakaiApiLama == null ? (servers[selected]['api'] ?? '0') : (pakaiApiLama! ? '1' : '0'),
    };
    final prefs = await SharedPreferences.getInstance();
    final yangDisimpan = servers.where((e) => e['saved'] != '0').toList();
    await prefs.setString('servers', jsonEncode(yangDisimpan));
  }

  void pilihServer(int i, {bool autoConnect = true}) {
    setState(() {
      selected = i;
      pakaiApiLama = (servers[i]['api'] == '1' || servers[i]['port'] == '8728') ? true : null;
      ipCtrl.text =
          (servers[i]['ip'] ?? '') + ':' + (servers[i]['port'] ?? '88');
      portCtrl.text = servers[i]['port'] ?? '88';
      userCtrl.text = servers[i]['user'] ?? '';
      passCtrl.text = servers[i]['pass'] ?? '';
      resource = null;
      active = [];
      secrets = [];
      putusCount = {};
      redamanMac = {};
      showActive = false;
      showInactive = false;
      status = ipCtrl.text.isEmpty
          ? 'Isi IP, port, username, password ${servers[i]['name']} lalu CONNECT'
          : 'MikroTik ${servers[i]['name']}';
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
    final hasil = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Tambah MikroTik'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                  controller: nama,
                  decoration: const InputDecoration(
                      labelText: 'Login Via (nama MikroTik)')),
              TextField(
                  controller: ip,
                  decoration:
                      const InputDecoration(labelText: 'IP Address port')),
              TextField(
                  controller: user,
                  decoration: const InputDecoration(labelText: 'User')),
              TextField(
                  controller: pass,
                  obscureText: true,
                  decoration: const InputDecoration(labelText: 'Password')),
              TextField(
                  controller: remote,
                  decoration: const InputDecoration(
                      labelText: 'IP Remote Pelanggan',
                      hintText: '103.76.109.143:18080')),
            ],
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Batal')),
          FilledButton(
              onPressed: () => Navigator.pop(context, 'simpan'),
              child: const Text('LOGIN DAN SIMPAN')),
        ],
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
      'remote': remote.text.trim(),
      'saved': '1',
    });
    pilihServer(servers.length - 1, autoConnect: false);
    await saveServers();
    connect();
  }

  Future<void> settingOlt() async {
    if (servers.isEmpty) return;
    final s = servers[selected];
    final ip = TextEditingController(text: s['oltIp'] ?? '');
    final user = TextEditingController(text: s['oltUser'] ?? 'zte');
    final pass = TextEditingController(text: s['oltPass'] ?? '');
    final pon = TextEditingController(text: s['oltPon'] ?? '1/3/2-8');
    final hasil = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Setting OLT'),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            TextField(controller: ip, decoration: const InputDecoration(labelText: 'IP OLT', hintText: '192.168.1.10')),
            TextField(controller: user, decoration: const InputDecoration(labelText: 'User OLT')),
            TextField(controller: pass, obscureText: true, decoration: const InputDecoration(labelText: 'Password OLT')),
            TextField(controller: pon, decoration: const InputDecoration(labelText: 'Port PON', hintText: '1/3/2-8')),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Batal')),
          FilledButton(onPressed: () => Navigator.pop(context, 'simpan'), child: const Text('SIMPAN')),
        ],
      ),
    );
    if (hasil == null) return;
    servers[selected] = {...s, 'oltIp': ip.text.trim(), 'oltUser': user.text.trim(), 'oltPass': pass.text, 'oltPon': pon.text.trim()};
    await saveServers();
    muatRedaman();
  }

  String macBersih(String m) => m.toLowerCase().replaceAll(RegExp(r'[^0-9a-f]'), '');

  Future<void> muatRedaman() async {
    if (servers.isEmpty) return;
    final s = servers[selected];
    final ip = (s['oltIp'] ?? '').trim();
    if (ip.isEmpty) return;
    setState(() => status = 'Mengambil redaman OLT...');
    try {
      // parse 1/3/2-8
      final pon = (s['oltPon'] ?? '1/3/2-8').trim();
      final m = RegExp(r'^(\d+)/(\d+)/(\d+)(?:-(\d+))?$').firstMatch(pon);
      if (m == null) throw Exception('Format PON salah, contoh 1/3/2-8');
      final slot = '${m.group(1)}/${m.group(2)}';
      final awal = int.parse(m.group(3)!);
      final akhir = int.parse(m.group(4) ?? m.group(3)!);

      final socket = await Socket.connect(ip.split(':').first, ip.contains(':') ? int.parse(ip.split(':')[1]) : 23, timeout: const Duration(seconds: 8));
      var teks = '';
      socket.listen((data) {
        final bersih = data.where((b) => b < 128).toList();
        teks += latin1.decode(bersih, allowInvalid: true);
      }, onError: (_) {}, onDone: () {});
      Future<void> kirim(String cmd, int tungguMs) async {
        socket.add(latin1.encode('$cmd\r\n'));
        await socket.flush();
        await Future.delayed(Duration(milliseconds: tungguMs));
      }
      await Future.delayed(const Duration(milliseconds: 800));
      await kirim(s['oltUser'] ?? 'zte', 800);
      await kirim(s['oltPass'] ?? '', 1200);
      await kirim('terminal length 0', 500);
      for (var p = awal; p <= akhir; p++) {
        await kirim('sho mac gpon olt gpon-olt_$slot/$p', 2500);
        await kirim('sho pon pow onu-rx gpon-olt_$slot/$p', 2500);
      }
      socket.destroy();

      // MAC: "1  1c27.04fe.d8af  125 ..." tapi port-nya dari urutan perintah,
      // jadi MAC dipasangkan lewat nomor ONU + redaman di bawah.
      // Redaman: "gpon-onu_1/3/2:1  -18.502(dbm)"
      final rxPerOnu = <String, String>{};
      for (final x in RegExp(r'gpon-onu_(\d+/\d+/\d+):(\d+)\s+(-?[\d.]+)').allMatches(teks)) {
        rxPerOnu['${x.group(1)}:${x.group(2)}'] = x.group(3)!;
      }
      // MAC per ONU: baris MAC tidak menyebut port, jadi urutkan per blok perintah.
      final hasil = <String, String>{};
      final blok = teks.split(RegExp(r'sho mac gpon olt gpon-olt_'));
      for (final b in blok.skip(1)) {
        final kepala = RegExp(r'^(\d+/\d+/\d+)').firstMatch(b);
        if (kepala == null) continue;
        final portPon = kepala.group(1)!;
        final isi = b.split('sho pon pow').first;
        for (final x in RegExp(r'^\s*(\d+)\s+([0-9a-fA-F]{4}\.[0-9a-fA-F]{4}\.[0-9a-fA-F]{4})', multiLine: true).allMatches(isi)) {
          final kunci = '$portPon:${x.group(1)}';
          final rx = rxPerOnu[kunci];
          if (rx != null) hasil[macBersih(x.group(2)!)] = '$rx|$kunci';
        }
      }
      if (!mounted) return;
      setState(() {
        redamanMac = hasil;
        final bt = teks.replaceAll(RegExp(r'\s+'), ' ');
        final i = bt.indexOf(RegExp(r'[0-9a-fA-F]{4}\.[0-9a-fA-F]{4}\.[0-9a-fA-F]{4}'));
        final potong = i < 0 ? 'MAC ora ketemu blas' : bt.substring(i > 100 ? i - 100 : 0);
        status = 'ONU ${hasil.length}: ${potong.length > 400 ? potong.substring(0, 400) : potong}';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => status = 'Redaman gagal: $e');
    }
  }

  String teksRedaman(dynamic e) {
    final mac = macBersih('${e['caller-id'] ?? ''}');
    final r = redamanMac[mac];
    if (r == null) return 'Redaman: -';
    final p = r.split('|');
    return 'Redaman: ${p[0]} dBm  (ONU ${p[1]})';
  }

  Color warnaRedaman(dynamic e) {
    final r = redamanMac[macBersih('${e['caller-id'] ?? ''}')];
    if (r == null) return Colors.green;
    final v = double.tryParse(r.split('|').first) ?? 0;
    if (v <= -27) return Colors.red;
    if (v <= -24) return Colors.orange;
    return Colors.green;
  }
  
  Future<dynamic> api(String method, String path,
      [Map<String, dynamic>? body]) async {
    if (pakaiApiLama == true) return await apiLama(method, path, body);
    try {
      final client = HttpClient();
      client.connectionTimeout = const Duration(seconds: 5);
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
      final res = await req.close().timeout(const Duration(seconds: 10));
      final text = await res.transform(utf8.decoder).join();
      client.close();
      if (res.statusCode == 404) {
        pakaiApiLama = true;
        return await apiLama(method, path, body);
      }
      if (res.statusCode >= 400) {
        throw Exception('Error ${res.statusCode}: $text');
      }
      pakaiApiLama = false;
      if (text.isEmpty) return null;
      return jsonDecode(text);
    } catch (e) {
      if (pakaiApiLama == false) rethrow;
      pakaiApiLama = true;
      saveServers();
      return await apiLama(method, path, body);
    }
  }

  Future<dynamic> apiLama(String method, String path,
      [Map<String, dynamic>? body]) async {
    final socket =
        await Socket.connect(host, port, timeout: const Duration(seconds: 10));
    final masuk = <int>[];
    var posisi = 0;
    final penunggu = <Completer<void>>[];
    socket.listen((data) {
      masuk.addAll(data);
      for (final c in penunggu) {
        if (!c.isCompleted) c.complete();
      }
      penunggu.clear();
    }, onError: (_) {}, onDone: () {});

    Future<void> tunggu(int jumlah) async {
      while (masuk.length - posisi < jumlah) {
        final c = Completer<void>();
        penunggu.add(c);
        await c.future.timeout(const Duration(seconds: 15));
      }
    }

    Future<String> bacaKata() async {
      await tunggu(1);
      var len = masuk[posisi++];
      if ((len & 0x80) == 0) {
      } else if ((len & 0xC0) == 0x80) {
        await tunggu(1);
        len = ((len & 0x3F) << 8) + masuk[posisi++];
      } else if ((len & 0xE0) == 0xC0) {
        await tunggu(2);
        len = ((len & 0x1F) << 16) +
            (masuk[posisi] << 8) +
            masuk[posisi + 1];
        posisi += 2;
      } else if ((len & 0xF0) == 0xE0) {
        await tunggu(3);
        len = ((len & 0x0F) << 24) +
            (masuk[posisi] << 16) +
            (masuk[posisi + 1] << 8) +
            masuk[posisi + 2];
        posisi += 3;
      } else {
        await tunggu(4);
        len = (masuk[posisi] << 24) +
            (masuk[posisi + 1] << 16) +
            (masuk[posisi + 2] << 8) +
            masuk[posisi + 3];
        posisi += 4;
      }
      await tunggu(len);
      final bytes = masuk.sublist(posisi, posisi + len);
      posisi += len;
      if (posisi > 65536) {
        masuk.removeRange(0, posisi);
        posisi = 0;
      }
      return utf8.decode(bytes, allowMalformed: true);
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
    await saveServers();
    setState(() {
      loading = true;
      status = 'Mengambil data ${servers[selected]['name']}...';
    });
    try {
      final r = await api('GET',
          'system/resource?.proplist=cpu-load,free-memory,total-memory,uptime,version');
      final a =
          await api('GET', 'ppp/active?.proplist=name,address,uptime,caller-id');
      final s = await api('GET', 'ppp/secret?.proplist=name,disabled,last-logged-out');
      setState(() {
        resource = r;
        active = a is List ? a : [];
        secrets = s is List ? s : [];
        status = 'Terhubung ke ${servers[selected]['name']}';
      });
      muatLogPutus();
      muatRedaman();
    } catch (e) {
      setState(() => status = 'Gagal: $e');
    }
    setState(() => loading = false);
  }

  Future<void> muatLogPutus() async {
    try {
      final logs = await api('GET', 'log?.proplist=message');
      if (logs is! List) return;
      final namaSecret = <String>{
        for (final c in secrets) (c['name'] ?? '').toString()
      };
      final counts = <String, int>{};
      final pola = RegExp(r'pppoe-([^>]+)>');
      for (final l in logs) {
        final msg = (l['message'] ?? '').toString();
        final kecil = msg.toLowerCase();
        if (!kecil.contains('disconnected') &&
            !kecil.contains('terminating')) {
          continue;
        }
        final m = pola.firstMatch(msg);
        if (m == null) continue;
        final name = m.group(1)!;
        if (namaSecret.contains(name)) {
          counts[name] = (counts[name] ?? 0) + 1;
        }
      }
      if (!mounted) return;
      setState(() {
        putusCount = counts;
        active.sort((x, y) =>
            (counts[y['name']] ?? 0).compareTo(counts[x['name']] ?? 0));
      });
    } catch (_) {}
  }
  
  int kunciMati(Map s){final t='${s['last-logged-out']??''}'.trim();if(t.isEmpty)return 0;final d=DateTime.tryParse(t.replaceAll('/','-'));if(d!=null)return d.millisecondsSinceEpoch;final p=t.split(RegExp(r'[/ :]+'));const bln={'jan':1,'feb':2,'mar':3,'apr':4,'may':5,'jun':6,'jul':7,'aug':8,'sep':9,'oct':10,'nov':11,'dec':12};if(p.length<6)return 0;return DateTime(int.parse(p[2]),bln[p[0].toLowerCase()]??1,int.parse(p[1]),int.parse(p[3]),int.parse(p[4]),int.parse(p[5])).millisecondsSinceEpoch;}
  List<dynamic> get inactive {
    final activeNames = active.map((e) => e['name'].toString()).toSet();
    return secrets
        .where((e) =>
            e['disabled'] != 'true' &&
            !activeNames.contains(e['name'].toString()))
        .toList()..sort((a,b)=>kunciMati(a).compareTo(kunciMati(b)));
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
    await hapusRemote();
    try {
      final rules =
          await api('GET', 'ip/firewall/nat?.proplist=.id,comment');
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
    final portRemote = remotePelanggan.contains(':')
        ? remotePelanggan.split(':').last
        : '18080';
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
      await launchUrl(Uri.parse('http://$host:$portRemote'),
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
    final dihapus = servers.removeAt(selected);
    if (selected >= servers.length) {
      selected = servers.isEmpty ? 0 : servers.length - 1;
    }
    final prefs = await SharedPreferences.getInstance();
    final yangDisimpan = servers.where((e) => e['saved'] != '0').toList();
    await prefs.setString('servers', jsonEncode(yangDisimpan));
    setState(() => status = '${dihapus['name']} dihapus');
    if (servers.isNotEmpty) {
      pilihServer(selected);
    } else {
      setState(() {
        resource = null;
        active = [];
        secrets = [];
      });
      ipCtrl.clear();
      portCtrl.text = '8728';
      userCtrl.clear();
      passCtrl.clear();
    }
  }

  @override
  Widget build(BuildContext context) {
    final cpu = resource?['cpu-load'] ?? '-';
    final ramPersen = resource == null
        ? 0.0
        : 1 -
            (double.parse(resource!['free-memory']) /
                double.parse(resource!['total-memory']));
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
                  label: Text(servers[i]['name']!),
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
          const SizedBox(height: 8),
          OutlinedButton.icon(
              onPressed: servers.isEmpty ? null : settingOlt,
              icon: const Icon(Icons.settings_input_antenna),
              label: const Text('Setting OLT (Redaman)')),
          const SizedBox(height: 12),
          Text(status,
              style: const TextStyle(fontWeight: FontWeight.bold)),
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
                        leading: Icon(Icons.circle,
                            color: warnaRedaman(e), size: 14),
                        title: Text(e['name'].toString()),
                        subtitle: Text(
                            'IP ${e['address']}  •  online ${e['uptime']}\n'
                            '${teksRedaman(e)}\n'
                            'Putus di log: ${putusCount[e['name']] ?? 0} kali'),
                        trailing: FilledButton(
                            onPressed:
                                loading ? null : () => remoteModem(e),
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
                        subtitle: Text(
                           '${lamaMati(e)} •  Putus di log: ${putusCount[e['name']] ?? 0} kali'),
                      ))),
          ],
        ],
      ),
    );
  }
}
