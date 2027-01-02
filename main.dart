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
    if (p.length >= 6) d = DateTime(int.parse(p[2]), bln[p[0].toLowerCase()] ?? 1, int.parse(p[1]), int.parse(p[3]), int.parse(p[4]), int.parse(p[5]));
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
  Widget build(BuildContext context) => MaterialApp(debugShowCheckedModeBanner: false, title: 'Miko Kontrol', theme: ThemeData(colorSchemeSeed: Colors.teal, useMaterial3: true), home: const HomePage());
}
class HomePage extends StatefulWidget {
  const HomePage({super.key});
  @override
  State<HomePage> createState() => _HomePageState();
}
class _HomePageState extends State<HomePage> {
  final ipCtrl = TextEditingController(), portCtrl = TextEditingController(), userCtrl = TextEditingController(), passCtrl = TextEditingController(), searchCtrl = TextEditingController(), modemPortCtrl = TextEditingController(text: '80');
  List<Map<String, String>> servers = [];
  int selected = 0;
  bool loading = false, showActive = false, showInactive = false;
  bool? pakaiApiLama;
  String status = 'Pilih MikroTik di atas';
  Map<String, dynamic>? resource;
  List<dynamic> active = [], secrets = [];
  Map<String, int> putusCount = {};
  Map<String, String> redamanMac = {};
  String? remoteId, remoteUser;
  Timer? remoteTimer;
  String get host => ipCtrl.text.trim().split(':').first;
  int get port => int.tryParse(portCtrl.text.trim()) ?? 88;
  @override
  void initState() { super.initState(); loadServers(); }
  List<Map<String, String>> daftarOlt(Map<String, String> s) {
    if ((s['olts'] ?? '').isNotEmpty) {
      try { return (jsonDecode(s['olts']!) as List).map((e) => Map<String, String>.from(e)).toList(); } catch (_) {}
    }
    final hasil = <Map<String, String>>[];
    if ((s['oltIp'] ?? '').isNotEmpty) hasil.add({'jenis': 'ZTE', 'ip': s['oltIp']!, 'pass': s['oltPass'] ?? '', 'pon': s['oltPon'] ?? '1/3/1-8', 'snmp': ''});
    if ((s['hiosoIp'] ?? '').isNotEmpty) hasil.add({'jenis': 'Hioso', 'ip': s['hiosoIp']!, 'pass': s['hiosoPass'] ?? '', 'pon': s['hiosoPon'] ?? '1-2', 'snmp': ''});
    return hasil;
  }
  Future<void> loadServers() async {
    final prefs = await SharedPreferences.getInstance();
    final saved = prefs.getString('servers');
    if (saved != null) {
      final list = jsonDecode(saved) as List;
      if (list.isNotEmpty) servers = list.map((e) => Map<String, String>.from(e)).toList();
    }
    if (servers.isNotEmpty) pilihServer(0, autoConnect: false);
  }
  Future<void> saveServers() async {
    if (servers.isEmpty) return;
    final p = ipCtrl.text.trim().split(':');
    if (p.length > 1) { ipCtrl.text = p[0]; portCtrl.text = p[1]; }
    servers[selected] = {...servers[selected], 'name': servers[selected]['name']!, 'ip': ipCtrl.text.trim(), 'port': portCtrl.text.trim(), 'user': userCtrl.text.trim(), 'pass': passCtrl.text, 'remote': servers[selected]['remote'] ?? '', 'saved': servers[selected]['saved'] ?? '1', 'api': pakaiApiLama == null ? (servers[selected]['api'] ?? '0') : (pakaiApiLama! ? '1' : '0')};
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('servers', jsonEncode(servers.where((e) => e['saved'] != '0').toList()));
  }
  void pilihServer(int i, {bool autoConnect = true}) {
    setState(() {
      selected = i;
      pakaiApiLama = (servers[i]['api'] == '1' || servers[i]['port'] == '8728') ? true : null;
      ipCtrl.text = (servers[i]['ip'] ?? '') + ':' + (servers[i]['port'] ?? '88');
      portCtrl.text = servers[i]['port'] ?? '88';
      userCtrl.text = servers[i]['user'] ?? '';
      passCtrl.text = servers[i]['pass'] ?? '';
      resource = null; active = []; secrets = []; putusCount = {}; redamanMac = {};
      showActive = false; showInactive = false;
      status = 'MikroTik ${servers[i]['name']} (${daftarOlt(servers[i]).length} OLT)';
    });
    if (autoConnect && ipCtrl.text.isNotEmpty && passCtrl.text.isNotEmpty) connect();
  }
  Future<void> tambahMikrotik() async {
    final nama = TextEditingController(), ip = TextEditingController(), portBaru = TextEditingController(text: '88'), user = TextEditingController(text: 'kontrol'), pass = TextEditingController(), remote = TextEditingController();
    final oltIp = TextEditingController(), oltPass = TextEditingController(), oltPon = TextEditingController(text: '1/3/1-8'), oltSnmp = TextEditingController();
    var jenis = 'ZTE';
    final hasil = await showDialog<String>(context: context, builder: (context) => StatefulBuilder(builder: (context, setDialog) => AlertDialog(title: const Text('Tambah MikroTik + OLT'), content: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
      TextField(controller: nama, decoration: const InputDecoration(labelText: 'Login Via (nama MikroTik)')),
      TextField(controller: ip, decoration: const InputDecoration(labelText: 'IP Address port')),
      TextField(controller: user, decoration: const InputDecoration(labelText: 'User')),
      TextField(controller: pass, obscureText: true, decoration: const InputDecoration(labelText: 'Password')),
      TextField(controller: remote, decoration: const InputDecoration(labelText: 'IP Remote Pelanggan', hintText: '103.76.109.143:18080')),
      const Padding(padding: EdgeInsets.only(top: 16), child: Text('OLT pertama (kosongkan jika tidak ada, bisa tambah lagi di Setting OLT)', style: TextStyle(fontWeight: FontWeight.bold))),
      DropdownButtonFormField<String>(value: jenis, decoration: const InputDecoration(labelText: 'Jenis OLT'), items: const [DropdownMenuItem(value: 'ZTE', child: Text('ZTE GPON')), DropdownMenuItem(value: 'Hioso', child: Text('Hioso EPON'))], onChanged: (v) => setDialog(() { jenis = v ?? 'ZTE'; oltPon.text = jenis == 'ZTE' ? '1/3/1-8' : '1-2'; })),
      TextField(controller: oltIp, decoration: const InputDecoration(labelText: 'IP OLT', hintText: '103.76.109.143:2323')),
      TextField(controller: oltPass, obscureText: true, decoration: InputDecoration(labelText: jenis == 'ZTE' ? 'Password OLT (user: zte)' : 'Password OLT (user: root)')),
      TextField(controller: oltPon, decoration: InputDecoration(labelText: 'Port PON', hintText: jenis == 'ZTE' ? '1/3/1-8,1/4/1-8' : '1-2')),
      if (jenis == 'ZTE') TextField(controller: oltSnmp, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Port SNMP (kosong = 161)', hintText: '16101')),
    ])), actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('Batal')), FilledButton(onPressed: () => Navigator.pop(context, 'simpan'), child: const Text('LOGIN DAN SIMPAN'))])));
    if (hasil == null || nama.text.trim().isEmpty) return;
    final q = ip.text.trim().split(':');
    if (q.length > 1) { ip.text = q[0]; portBaru.text = q[1]; }
    final olts = oltIp.text.trim().isEmpty ? <Map<String, String>>[] : [{'jenis': jenis, 'ip': oltIp.text.trim(), 'pass': oltPass.text, 'pon': oltPon.text.trim(), 'snmp': oltSnmp.text.trim()}];
    servers.add({'name': nama.text.trim(), 'ip': ip.text.trim(), 'port': portBaru.text.trim(), 'user': user.text.trim(), 'pass': pass.text, 'remote': remote.text.trim(), 'saved': '1', 'olts': jsonEncode(olts)});
    pilihServer(servers.length - 1, autoConnect: false);
    await saveServers();
    connect();
  }
  Future<void> settingOlt() async {
    if (servers.isEmpty) return;
    final s = servers[selected];
    final daftar = daftarOlt(s).map((o) => {'jenis': o['jenis'] ?? 'ZTE', 'ip': TextEditingController(text: o['ip'] ?? ''), 'pass': TextEditingController(text: o['pass'] ?? ''), 'pon': TextEditingController(text: o['pon'] ?? ''), 'snmp': TextEditingController(text: o['snmp'] ?? '')}).toList();
    final hasil = await showDialog<String>(context: context, builder: (context) => StatefulBuilder(builder: (context, setDialog) => AlertDialog(
      title: Text('Daftar OLT ${s['name']} (${daftar.length})'),
      content: SizedBox(width: double.maxFinite, child: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
        for (var i = 0; i < daftar.length; i++) Card(child: Padding(padding: const EdgeInsets.all(12), child: Column(children: [
          Row(children: [Expanded(child: Text('OLT ${i + 1}', style: const TextStyle(fontWeight: FontWeight.bold))), IconButton(icon: const Icon(Icons.delete, color: Colors.red), onPressed: () => setDialog(() => daftar.removeAt(i)))]),
          DropdownButtonFormField<String>(value: daftar[i]['jenis'] as String, decoration: const InputDecoration(labelText: 'Jenis OLT'), items: const [DropdownMenuItem(value: 'ZTE', child: Text('ZTE GPON')), DropdownMenuItem(value: 'Hioso', child: Text('Hioso EPON'))], onChanged: (v) => setDialog(() { daftar[i]['jenis'] = v ?? 'ZTE'; (daftar[i]['pon'] as TextEditingController).text = v == 'ZTE' ? '1/3/1-8' : '1-2'; })),
          TextField(controller: daftar[i]['ip'] as TextEditingController, decoration: const InputDecoration(labelText: 'IP OLT', hintText: '103.76.109.143:2323')),
          TextField(controller: daftar[i]['pass'] as TextEditingController, obscureText: true, decoration: InputDecoration(labelText: daftar[i]['jenis'] == 'ZTE' ? 'Password (user: zte)' : 'Password (user: root)')),
          TextField(controller: daftar[i]['pon'] as TextEditingController, decoration: InputDecoration(labelText: 'Port PON', hintText: daftar[i]['jenis'] == 'ZTE' ? '1/3/1-8,1/4/1-8' : '1-2')),
          if (daftar[i]['jenis'] == 'ZTE') TextField(controller: daftar[i]['snmp'] as TextEditingController, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Port SNMP (kosong = 161)', hintText: '16101')),
        ]))),
        const SizedBox(height: 8),
        OutlinedButton.icon(onPressed: () => setDialog(() => daftar.add({'jenis': 'ZTE', 'ip': TextEditingController(), 'pass': TextEditingController(), 'pon': TextEditingController(text: '1/3/1-8'), 'snmp': TextEditingController()})), icon: const Icon(Icons.add), label: const Text('Tambah OLT')),
      ]))),
      actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('Batal')), FilledButton(onPressed: () => Navigator.pop(context, 'simpan'), child: const Text('SIMPAN'))],
    )));
    if (hasil == null) return;
    final olts = daftar.where((o) => (o['ip'] as TextEditingController).text.trim().isNotEmpty).map((o) => {'jenis': o['jenis'] as String, 'ip': (o['ip'] as TextEditingController).text.trim(), 'pass': (o['pass'] as TextEditingController).text, 'pon': (o['pon'] as TextEditingController).text.trim(), 'snmp': (o['snmp'] as TextEditingController).text.trim()}).toList();
    servers[selected] = {...s, 'olts': jsonEncode(olts)};
    await saveServers();
    muatRedaman();
  }
  String macBersih(String m) => m.toLowerCase().replaceAll(RegExp(r'[^0-9a-f]'), '');
  Future<Map<String, String>> snmpRx(String ip, String community, [int kolom = 10, int snmpPort = 161]) async {
    List<int> len(int n) => n < 128 ? [n] : [0x81, n];
    List<int> tlv(int tag, List<int> isi) => [tag, ...len(isi.length), ...isi];
    List<int> oidBytes(List<int> o) {
      final b = <int>[o[0] * 40 + o[1]];
      for (final v in o.skip(2)) { final t = <int>[v & 0x7f]; var x = v >> 7; while (x > 0) { t.insert(0, (x & 0x7f) | 0x80); x >>= 7; } b.addAll(t); }
      return tlv(0x06, b);
    }
    List<int> intBytes(int v) {
      final b = <int>[]; var x = v;
      do { b.insert(0, x & 0xff); x >>= 8; } while (x > 0);
      if (b[0] & 0x80 != 0) b.insert(0, 0);
      return tlv(0x02, b);
    }
    List<dynamic> baca(List<int> d, int pos) {
      final tag = d[pos]; var p = pos + 1; var n = d[p++];
      if (n & 0x80 != 0) { final k = n & 0x7f; n = 0; for (var i = 0; i < k; i++) n = (n << 8) | d[p++]; }
      return [tag, d.sublist(p, p + n), p + n - pos];
    }
    List<int> oidBaca(List<int> b) {
      final o = <int>[b[0] ~/ 40, b[0] % 40]; var v = 0;
      for (final c in b.skip(1)) { v = (v << 7) | (c & 0x7f); if (c & 0x80 == 0) { o.add(v); v = 0; } }
      return o;
    }
    final dasar = [1,3,6,1,4,1,3902,1012,3,50,12,1,1,kolom];
    final hasil = <String, String>{};
    final udp = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
    var sekarang = dasar; var id = 1;
    try {
      while (true) {
        final vb = tlv(0x30, [...oidBytes(sekarang), 0x05, 0x00]);
        final pdu = tlv(0xa5, [...intBytes(id++), ...intBytes(0), ...intBytes(50), ...tlv(0x30, vb)]);
        final paket = tlv(0x30, [...intBytes(1), ...tlv(0x04, latin1.encode(community)), ...pdu]);
        final penunggu = Completer<List<int>>();
        final sub = udp.listen((e) { if (e == RawSocketEvent.read) { final dg = udp.receive(); if (dg != null && !penunggu.isCompleted) penunggu.complete(dg.data); } });
        udp.send(paket, InternetAddress(ip), snmpPort);
        final jawab = await penunggu.future.timeout(const Duration(seconds: 5));
        await sub.cancel();
        final luar = baca(jawab, 0)[1] as List<int>; var pos = 0;
        pos += baca(luar, pos)[2] as int; pos += baca(luar, pos)[2] as int;
        final pduIsi = baca(luar, pos)[1] as List<int>; pos = 0;
        pos += baca(pduIsi, pos)[2] as int; pos += baca(pduIsi, pos)[2] as int; pos += baca(pduIsi, pos)[2] as int;
        final daftar = baca(pduIsi, pos)[1] as List<int>; pos = 0; var maju = false;
        while (pos < daftar.length) {
          final satu = baca(daftar, pos); pos += satu[2] as int;
          final isi = satu[1] as List<int>; final o = baca(isi, 0);
          final oid = oidBaca(o[1] as List<int>); final nilai = baca(isi, o[2] as int);
          if (oid.length != dasar.length + 2 || oid.sublist(0, dasar.length).join('.') != dasar.join('.')) return hasil;
          sekarang = oid; maju = true;
          if (nilai[0] == 0x82) return hasil;
          var raw = 0;
          for (final c in nilai[1] as List<int>) raw = (raw << 8) | c;
          if (raw == 0 || raw == 65535) continue;
          final ifIndex = oid[dasar.length];
          final kunci = '${(ifIndex >> 16) & 0xff}/${(ifIndex >> 8) & 0xff}/${ifIndex & 0xff}:${oid.last}';
          if (kolom == 6) {
            var t = raw > 32767 ? raw - 65536 : raw;
            var suhu = t >= 10000 ? t / 256 : t >= 1000 ? t / 100 : t >= 200 ? t / 10 : t.toDouble();
            if (suhu > 0 && suhu < 120) hasil[kunci] = suhu.toStringAsFixed(0);
          } else hasil[kunci] = (-30 + raw * 0.002).toStringAsFixed(3);
        }
        if (!maju) return hasil;
      }
    } finally { udp.close(); }
  }
  Future<Map<String, String>> muatZte(Map<String, String> s, Map<String, String> olt) async {
    final ip = (olt['ip'] ?? '').trim();
    if (ip.isEmpty) return {};
    final snmpPort = int.tryParse(olt['snmp'] ?? '') ?? 161;
    final kunciCache = 'macOnu_${s['name']}_$ip';
    try {
      final prefs = await SharedPreferences.getInstance();
      final cache = prefs.getString(kunciCache) ?? prefs.getString('macOnu_${s['name']}');
      if (cache != null) {
        final peta = Map<String, String>.from(jsonDecode(cache));
        final rx = await snmpRx(ip.split(':').first, 'public', 10, snmpPort);
        final suhu = await snmpRx(ip.split(':').first, 'public', 6, snmpPort);
        final hasil = <String, String>{};
        peta.forEach((mac, kunci) { if (rx[kunci] != null) hasil[mac] = '${rx[kunci]}|ZTE $ip $kunci|${suhu[kunci] ?? '-'}'; });
        if (hasil.isNotEmpty) return hasil;
      }
    } catch (_) {}
    final daftarPon = <String>[];
    for (final bagian in (olt['pon'] ?? '1/3/1-8').split(',')) {
      final m = RegExp(r'^(\d+)/(\d+)/(\d+)(?:-(\d+))?$').firstMatch(bagian.trim());
      if (m == null) throw Exception('Format PON ZTE $ip salah, contoh 1/3/1-8,1/4/1-8');
      final awal = int.parse(m.group(3)!), akhir = int.parse(m.group(4) ?? m.group(3)!);
      for (var p = awal; p <= akhir; p++) daftarPon.add('${m.group(1)}/${m.group(2)}/$p');
    }
    final socket = await Socket.connect(ip.split(':').first, ip.contains(':') ? int.parse(ip.split(':')[1]) : 23, timeout: const Duration(seconds: 8));
    var teks = '';
    socket.listen((data) { teks += latin1.decode(data.where((b) => b < 128).toList(), allowInvalid: true); }, onError: (_) {}, onDone: () {});
    Future<void> kirim(String cmd, int tungguMs) async { socket.add(latin1.encode('$cmd\r\n')); await socket.flush(); await Future.delayed(Duration(milliseconds: tungguMs)); }
    await Future.delayed(const Duration(milliseconds: 800));
    await kirim('zte', 800);
    await kirim(olt['pass'] ?? '', 1200);
    await kirim('terminal length 0', 500);
    for (final pon in daftarPon) {
      await kirim('sho mac gpon olt gpon-olt_$pon', 1500);
      await kirim('sho pon pow onu-rx gpon-olt_$pon', 1500);
    }
    socket.destroy();
    final rxPerOnu = <String, String>{};
    for (final x in RegExp(r'gpon-onu_(\d+/\d+/\d+):(\d+)\s+(-?[\d.]+)').allMatches(teks)) rxPerOnu['${x.group(1)}:${x.group(2)}'] = x.group(3)!;
    final hasil = <String, String>{};
    for (final x in RegExp(r'([0-9a-fA-F]{4}\.[0-9a-fA-F]{4}\.[0-9a-fA-F]{4})\s+\d+\s+Dynamic\s+gpon-onu_(\d+/\d+/\d+):(\d+)').allMatches(teks)) {
      final kunci = '${x.group(2)}:${x.group(3)}'; final rx = rxPerOnu[kunci];
      if (rx != null) hasil[macBersih(x.group(1)!)] = '$rx|ZTE $ip $kunci|-';
    }
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(kunciCache, jsonEncode({for (final e in hasil.entries) e.key: e.value.split('|')[1].split(' ').last}));
    return hasil;
  }
  Future<Map<String, String>> muatHioso(Map<String, String> olt) async {
    final ip = (olt['ip'] ?? '').trim();
    if (ip.isEmpty) return {};
    final daftarPon = <int>[];
    for (final bagian in (olt['pon'] ?? '1-2').split(',')) {
      final m = RegExp(r'^(\d+)(?:-(\d+))?$').firstMatch(bagian.trim());
      if (m == null) throw Exception('Format PON Hioso $ip salah, contoh 1-2');
      final awal = int.parse(m.group(1)!), akhir = int.parse(m.group(2) ?? m.group(1)!);
      for (var p = awal; p <= akhir; p++) daftarPon.add(p);
    }
    final socket = await Socket.connect(ip.split(':').first, ip.contains(':') ? int.parse(ip.split(':')[1]) : 23, timeout: const Duration(seconds: 8));
    var teks = '';
    socket.listen((data) { teks += latin1.decode(data.where((b) => b < 128).toList(), allowInvalid: true); }, onError: (_) {}, onDone: () {});
    Future<void> kirim(String cmd, int tungguMs) async { socket.add(latin1.encode('$cmd\r\n')); await socket.flush(); await Future.delayed(Duration(milliseconds: tungguMs)); }
    await Future.delayed(const Duration(milliseconds: 800));
    await kirim('root', 800);
    await kirim(olt['pass'] ?? '', 1000);
    await kirim('enable', 600);
    await kirim('configure terminal', 600);
    await kirim('epon', 600);
    for (final p in daftarPon) {
      for (var onu = 1; onu <= 64; onu++) {
        socket.add(latin1.encode('show link mac-address 1/$p:$onu\r\nshow optical-ddm onu 0/1/$p:$onu\r\n'));
        await socket.flush();
        await Future.delayed(const Duration(milliseconds: 25));
      }
    }
    await Future.delayed(const Duration(seconds: 3));
    socket.destroy();
    final macPerOnu = <String, String>{}, rxPerOnu = <String, String>{}, suhuPerOnu = <String, String>{};
    final cocok = RegExp(r'show (?:link mac-address 1/(\d+):(\d+)|optical-ddm onu 0/1/(\d+):(\d+))').allMatches(teks).toList();
    for (var i = 0; i < cocok.length; i++) {
      final x = cocok[i];
      final isi = teks.substring(x.end, i + 1 < cocok.length ? cocok[i + 1].start : teks.length);
      if (x.group(1) != null) {
        final mac = RegExp(r'([0-9a-fA-F]{2}(?::[0-9a-fA-F]{2}){5})').firstMatch(isi);
        if (mac != null) macPerOnu['${x.group(1)}:${x.group(2)}'] = macBersih(mac.group(1)!);
      } else {
        final kunci = '${x.group(3)}:${x.group(4)}';
        final rx = RegExp(r'RxPower\s*:\s*(-?[\d.]+)').firstMatch(isi);
        final suhu = RegExp(r'Temperature\s*:\s*(-?[\d.]+)').firstMatch(isi);
        if (rx != null) rxPerOnu[kunci] = rx.group(1)!;
        if (suhu != null) suhuPerOnu[kunci] = double.parse(suhu.group(1)!).toStringAsFixed(0);
      }
    }
    final hasil = <String, String>{};
    macPerOnu.forEach((kunci, mac) { if (rxPerOnu[kunci] != null) hasil[mac] = '${rxPerOnu[kunci]}|Hioso $ip 1/$kunci|${suhuPerOnu[kunci] ?? '-'}'; });
    return hasil;
  }
  Future<void> muatRedaman() async {
    if (servers.isEmpty) return;
    final s = servers[selected];
    final olts = daftarOlt(s);
    if (olts.isEmpty) return;
    if (mounted) setState(() => status = 'Mengambil ${olts.length} OLT barengan...');
    final gabung = <String, String>{};
    var pesan = '';
    var rampung = 0;
    await Future.wait(olts.map((olt) async {
      try {
        final hasil = olt['jenis'] == 'Hioso' ? await muatHioso(olt) : await muatZte(s, olt);
        gabung.addAll(hasil);
      } catch (e) { pesan += ' ${olt['jenis']} ${olt['ip']} gagal: $e'; }
      rampung++;
      if (mounted) setState(() { redamanMac = Map.from(gabung); status = 'OLT rampung $rampung/${olts.length}, ketemu ${gabung.length} ONU...'; });
    }));
    if (!mounted) return;
    setState(() { redamanMac = gabung; status = 'Terhubung, ${olts.length} OLT, redaman ketemu ${gabung.length} ONU$pesan'; });
  }
  String teksRedaman(dynamic e) {
    final r = redamanMac[macBersih('${e['caller-id'] ?? ''}')];
    if (r == null) return 'Redaman: -  •  Suhu: -';
    final p = r.split('|');
    return 'Redaman: ${p[0]} dBm  •  Suhu: ${p.length > 2 ? p[2] : '-'}°C  (ONU ${p[1]})';
  }
  Color warnaRedaman(dynamic e) {
    final r = redamanMac[macBersih('${e['caller-id'] ?? ''}')];
    if (r == null) return Colors.green;
    final v = double.tryParse(r.split('|').first) ?? 0;
    return v <= -27 ? Colors.red : v <= -24 ? Colors.orange : Colors.green;
  }
  Future<dynamic> api(String method, String path, [Map<String, dynamic>? body]) async {
    if (pakaiApiLama == true) return await apiLama(method, path, body);
    try {
      final client = HttpClient(); client.connectionTimeout = const Duration(seconds: 5);
      final req = await client.openUrl(method, Uri.parse('http://$host:$port/rest/$path'));
      req.headers.set(HttpHeaders.authorizationHeader, 'Basic ${base64Encode(utf8.encode('${userCtrl.text.trim()}:${passCtrl.text}'))}');
      req.headers.contentType = ContentType.json;
      if (body != null) { final bytes = utf8.encode(jsonEncode(body)); req.contentLength = bytes.length; req.add(bytes); }
      final res = await req.close().timeout(const Duration(seconds: 10));
      final text = await res.transform(utf8.decoder).join(); client.close();
      if (res.statusCode == 404) { pakaiApiLama = true; return await apiLama(method, path, body); }
      if (res.statusCode >= 400) throw Exception('Error ${res.statusCode}: $text');
      pakaiApiLama = false;
      return text.isEmpty ? null : jsonDecode(text);
    } catch (e) {
      if (pakaiApiLama == false) rethrow;
      pakaiApiLama = true; saveServers();
      return await apiLama(method, path, body);
    }
  }
  Future<dynamic> apiLama(String method, String path, [Map<String, dynamic>? body]) async {
    final socket = await Socket.connect(host, port, timeout: const Duration(seconds: 10));
    final masuk = <int>[]; var posisi = 0; final penunggu = <Completer<void>>[];
    socket.listen((data) { masuk.addAll(data); for (final c in penunggu) { if (!c.isCompleted) c.complete(); } penunggu.clear(); }, onError: (_) {}, onDone: () {});
    Future<void> tunggu(int jumlah) async { while (masuk.length - posisi < jumlah) { final c = Completer<void>(); penunggu.add(c); await c.future.timeout(const Duration(seconds: 15)); } }
    Future<String> bacaKata() async {
      await tunggu(1); var len = masuk[posisi++];
      if ((len & 0x80) == 0) {} else if ((len & 0xC0) == 0x80) { await tunggu(1); len = ((len & 0x3F) << 8) + masuk[posisi++]; }
      else if ((len & 0xE0) == 0xC0) { await tunggu(2); len = ((len & 0x1F) << 16) + (masuk[posisi] << 8) + masuk[posisi + 1]; posisi += 2; }
      else if ((len & 0xF0) == 0xE0) { await tunggu(3); len = ((len & 0x0F) << 24) + (masuk[posisi] << 16) + (masuk[posisi + 1] << 8) + masuk[posisi + 2]; posisi += 3; }
      else { await tunggu(4); len = (masuk[posisi] << 24) + (masuk[posisi + 1] << 16) + (masuk[posisi + 2] << 8) + masuk[posisi + 3]; posisi += 4; }
      await tunggu(len);
      final bytes = masuk.sublist(posisi, posisi + len); posisi += len;
      if (posisi > 65536) { masuk.removeRange(0, posisi); posisi = 0; }
      return utf8.decode(bytes, allowMalformed: true);
    }
    void kirimKata(String kata) {
      final bytes = utf8.encode(kata); final len = bytes.length;
      if (len < 0x80) socket.add([len]);
      else if (len < 0x4000) socket.add([(len >> 8) | 0x80, len & 0xFF]);
      else if (len < 0x200000) socket.add([(len >> 16) | 0xC0, (len >> 8) & 0xFF, len & 0xFF]);
      else socket.add([(len >> 24) | 0xE0, (len >> 16) & 0xFF, (len >> 8) & 0xFF, len & 0xFF]);
      socket.add(bytes);
    }
    Future<List<Map<String, String>>> perintah(List<String> kata) async {
      for (final k in kata) kirimKata(k); kirimKata('');
      final hasil = <Map<String, String>>[];
      while (true) {
        final baris = <String>[]; var kata1 = await bacaKata();
        while (kata1.isNotEmpty) { baris.add(kata1); kata1 = await bacaKata(); }
        if (baris.isEmpty) continue;
        final peta = <String, String>{};
        for (final b in baris.skip(1)) { final i = b.indexOf('=', 1); if (i > 0) peta[b.substring(1, i)] = b.substring(i + 1); }
        if (baris.first == '!re') hasil.add(peta);
        if (baris.first == '!trap') throw Exception(peta['message'] ?? 'API error');
        if (baris.first == '!done') { if (peta.isNotEmpty) hasil.add(peta); return hasil; }
      }
    }
    try {
      await perintah(['/login', '=name=${userCtrl.text.trim()}', '=password=${passCtrl.text}']);
      final bersih = path.split('?').first;
      final query = path.contains('?') ? path.split('?').last : '';
      if (method == 'GET') {
        final kata = ['/$bersih/print'];
        if (query.startsWith('.proplist=')) kata.add('=$query');
        final hasil = await perintah(kata);
        return bersih == 'system/resource' ? (hasil.isEmpty ? {} : hasil.first) : hasil;
      }
      if (method == 'PUT') {
        final kata = ['/$bersih/add'];
        body?.forEach((k, v) => kata.add('=$k=$v'));
        final hasil = await perintah(kata);
        return {'.id': hasil.isEmpty ? '' : (hasil.first['ret'] ?? '')};
      }
      if (method == 'DELETE') {
        final potong = bersih.split('/'); final id = potong.removeLast();
        await perintah(['/${potong.join('/')}/remove', '=.id=$id']);
        return null;
      }
      throw Exception('Method $method tidak didukung API lama');
    } finally { socket.destroy(); }
  }
  Future<void> connect() async {
    await saveServers();
    setState(() { loading = true; status = 'Mengambil data ${servers[selected]['name']}...'; });
    try {
      final r = await api('GET', 'system/resource?.proplist=cpu-load,free-memory,total-memory,uptime,version');
      final a = await api('GET', 'ppp/active?.proplist=name,address,uptime,caller-id');
      final s = await api('GET', 'ppp/secret?.proplist=name,disabled,last-logged-out');
      setState(() { resource = r; active = a is List ? a : []; secrets = s is List ? s : []; status = 'Terhubung ke ${servers[selected]['name']}'; });
      muatLogPutus(); muatRedaman();
    } catch (e) { setState(() => status = 'Gagal: $e'); }
    setState(() => loading = false);
  }
  Future<void> muatLogPutus() async {
    try {
      final logs = await api('GET', 'log?.proplist=message');
      if (logs is! List) return;
      final namaSecret = <String>{for (final c in secrets) (c['name'] ?? '').toString()};
      final counts = <String, int>{}; final pola = RegExp(r'pppoe-([^>]+)>');
      for (final l in logs) {
        final msg = (l['message'] ?? '').toString(); final kecil = msg.toLowerCase();
        if (!kecil.contains('disconnected') && !kecil.contains('terminating')) continue;
        final m = pola.firstMatch(msg); if (m == null) continue;
        if (namaSecret.contains(m.group(1)!)) counts[m.group(1)!] = (counts[m.group(1)!] ?? 0) + 1;
      }
      if (!mounted) return;
      setState(() { putusCount = counts; active.sort((x, y) => (counts[y['name']] ?? 0).compareTo(counts[x['name']] ?? 0)); });
    } catch (_) {}
  }
  int kunciMati(Map s){final t='${s['last-logged-out']??''}'.trim();if(t.isEmpty)return 0;final d=DateTime.tryParse(t.replaceAll('/','-'));if(d!=null)return d.millisecondsSinceEpoch;final p=t.split(RegExp(r'[/ :]+'));const bln={'jan':1,'feb':2,'mar':3,'apr':4,'may':5,'jun':6,'jul':7,'aug':8,'sep':9,'oct':10,'nov':11,'dec':12};if(p.length<6)return 0;return DateTime(int.parse(p[2]),bln[p[0].toLowerCase()]??1,int.parse(p[1]),int.parse(p[3]),int.parse(p[4]),int.parse(p[5])).millisecondsSinceEpoch;}
  List<dynamic> get inactive {
    final activeNames = active.map((e) => e['name'].toString()).toSet();
    return secrets.where((e) => e['disabled'] != 'true' && !activeNames.contains(e['name'].toString())).toList()..sort((a,b)=>kunciMati(a).compareTo(kunciMati(b)));
  }
  bool cocok(String name) => name.toLowerCase().contains(searchCtrl.text.trim().toLowerCase());
  Future<void> hapusRemote() async {
    remoteTimer?.cancel();
    if (remoteId != null) { try { await api('DELETE', 'ip/firewall/nat/$remoteId'); } catch (_) {} }
    setState(() { remoteId = null; remoteUser = null; });
  }
  Future<void> remoteModem(dynamic pelanggan) async {
    await hapusRemote();
    try {
      final rules = await api('GET', 'ip/firewall/nat?.proplist=.id,comment');
      if (rules is List) for (final r in rules) if ((r['comment'] ?? '').toString().startsWith('MIKO-REMOTE')) { try { await api('DELETE', 'ip/firewall/nat/${r['.id']}'); } catch (_) {} }
    } catch (_) {}
    final remotePelanggan = servers.isEmpty ? '' : (servers[selected]['remote'] ?? '');
    final portRemote = remotePelanggan.contains(':') ? remotePelanggan.split(':').last : '18080';
    try {
      final hasil = await api('PUT', 'ip/firewall/nat', {'chain': 'dstnat', 'action': 'dst-nat', 'protocol': 'tcp', 'dst-port': portRemote, 'to-addresses': pelanggan['address'].toString(), 'to-ports': modemPortCtrl.text.trim(), 'comment': 'MIKO-REMOTE-${pelanggan['name']}'});
      setState(() { remoteId = hasil['.id'].toString(); remoteUser = pelanggan['name'].toString(); status = 'Remote aktif: $remoteUser'; });
      remoteTimer = Timer(const Duration(minutes: 10), hapusRemote);
      await launchUrl(Uri.parse('http://$host:$portRemote'), mode: LaunchMode.externalApplication);
    } catch (e) { setState(() => status = 'Gagal remote: $e'); }
    setState(() => loading = false);
  }
  String gb(dynamic bytes) => ((double.tryParse(bytes.toString()) ?? 0) / 1000000000).toStringAsFixed(1);
  Widget headerKlik(String judul, int jumlah, Color warna, bool terbuka, VoidCallback onTap) => Card(child: ListTile(leading: Icon(Icons.circle, color: warna, size: 16), title: Text('$judul ($jumlah)', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: warna)), trailing: Icon(terbuka ? Icons.expand_less : Icons.expand_more), onTap: onTap));
  Future<void> hapusMikrotik() async {
    if (servers.isEmpty) return;
    final nama = servers[selected]['name'] ?? 'MikroTik ini';
    final ok = await showDialog<bool>(context: context, builder: (c) => AlertDialog(title: const Text('Hapus MikroTik?'), content: Text('Hapus $nama dari daftar?'), actions: [TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Batal')), FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Hapus'))]));
    if (ok != true) return;
    final dihapus = servers.removeAt(selected);
    if (selected >= servers.length) selected = servers.isEmpty ? 0 : servers.length - 1;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('servers', jsonEncode(servers.where((e) => e['saved'] != '0').toList()));
    setState(() => status = '${dihapus['name']} dihapus');
    if (servers.isNotEmpty) pilihServer(selected);
    else { setState(() { resource = null; active = []; secrets = []; }); ipCtrl.clear(); portCtrl.text = '8728'; userCtrl.clear(); passCtrl.clear(); }
  }
  @override
  Widget build(BuildContext context) {
    final cpu = resource?['cpu-load'] ?? '-';
    final ramPersen = resource == null ? 0.0 : 1 - (double.parse(resource!['free-memory']) / double.parse(resource!['total-memory']));
    final lagiCari = searchCtrl.text.trim().isNotEmpty;
    return Scaffold(appBar: AppBar(title: const Text('Miko Kontrol')), body: ListView(padding: const EdgeInsets.all(16), children: [
      Wrap(spacing: 8, children: [for (int i = 0; i < servers.length; i++) ChoiceChip(label: Text(servers[i]['name']!), selected: selected == i, onSelected: (_) async { await saveServers(); pilihServer(i); })]),
      const SizedBox(height: 8),
      Row(children: [Expanded(child: OutlinedButton.icon(onPressed: tambahMikrotik, icon: const Icon(Icons.add), label: const Text('Tambah MikroTik'))), const SizedBox(width: 8), Expanded(child: OutlinedButton.icon(onPressed: servers.isEmpty ? null : hapusMikrotik, icon: const Icon(Icons.delete), label: const Text('Hapus MikroTik')))]),
      const SizedBox(height: 8),
      OutlinedButton.icon(onPressed: servers.isEmpty ? null : settingOlt, icon: const Icon(Icons.settings_input_antenna), label: Text(servers.isEmpty ? 'Setting OLT' : 'Setting OLT (${daftarOlt(servers[selected]).length} OLT)')),
      const SizedBox(height: 12),
      Text(status, style: const TextStyle(fontWeight: FontWeight.bold)),
      const SizedBox(height: 12),
      FilledButton(onPressed: loading ? null : connect, child: Text(loading ? 'Loading...' : 'CONNECT / REFRESH')),
      if (resource != null) ...[
        const SizedBox(height: 16),
        Card(child: Padding(padding: const EdgeInsets.all(16), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('CPU: $cpu%', style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
          LinearProgressIndicator(value: (double.tryParse(cpu.toString()) ?? 0) / 100),
          const SizedBox(height: 12),
          Text('RAM terpakai: ${(ramPersen * 100).toStringAsFixed(0)}%  (bebas ${gb(resource!['free-memory'])} GB dari ${gb(resource!['total-memory'])} GB)'),
          LinearProgressIndicator(value: ramPersen),
          const SizedBox(height: 8),
          Text('Uptime: ${resource!['uptime']}   Versi: ${resource!['version']}'),
        ]))),
        if (remoteId != null) Card(color: Colors.orange.shade100, child: ListTile(title: Text('Remote aktif: $remoteUser'), subtitle: const Text('NAT otomatis terhapus dalam 10 menit'), trailing: FilledButton(onPressed: hapusRemote, child: const Text('Selesai Remote')))),
        const SizedBox(height: 12),
        Row(children: [Expanded(flex: 3, child: TextField(controller: searchCtrl, onChanged: (_) => setState(() {}), decoration: const InputDecoration(labelText: 'Cari pelanggan', border: OutlineInputBorder()))), const SizedBox(width: 8), Expanded(child: TextField(controller: modemPortCtrl, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Port modem', border: OutlineInputBorder())))]),
        const SizedBox(height: 12),
        headerKlik('PPPoE Aktif', active.length, Colors.green, showActive || lagiCari, () => setState(() => showActive = !showActive)),
        if (showActive || lagiCari) ...active.where((e) => cocok(e['name'].toString())).map((e) => Card(child: ListTile(leading: Icon(Icons.circle, color: warnaRedaman(e), size: 14), title: Text(e['name'].toString()), subtitle: Text('IP ${e['address']}  •  online ${e['uptime']}\n${teksRedaman(e)}\nPutus di log: ${putusCount[e['name']] ?? 0} kali'), trailing: FilledButton(onPressed: loading ? null : () => remoteModem(e), child: const Text('Remote'))))),
        headerKlik('PPPoE Nonaktif', inactive.length, Colors.red, showInactive || lagiCari, () => setState(() => showInactive = !showInactive)),
        if (showInactive || lagiCari) ...inactive.where((e) => cocok(e['name'].toString())).map((e) => Card(child: ListTile(leading: const Icon(Icons.circle, color: Colors.red, size: 14), title: Text(e['name'].toString()), subtitle: Text('${lamaMati(e)} •  Putus di log: ${putusCount[e['name']] ?? 0} kali')))),
      ],
    ]));
  }
}
