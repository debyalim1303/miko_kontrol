import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:crypto/crypto.dart';

class MikrotikApi {
  final String host;
  final int port;
  final String user;
  final String pass;
  Socket? _s;
  final _buf = <int>[];
  final _queue = <Completer<List<String>>>[];
  final _ready = <List<String>>[];
  List<String> _sentence = [];

  MikrotikApi(this.host, this.port, this.user, this.pass);

  Future<void> connect() async {
    _s = await Socket.connect(host, port,
        timeout: const Duration(seconds: 10));
    _s!.listen(_onData, onError: _onError, onDone: () {});
    try {
      var r = await _cmd(['/login', '=name=$user', '=password=$pass']);
      // RouterOS lama (sebelum 6.43): login pakai challenge MD5
      for (var row in r) {
        var ret = row['ret'];
        if (ret != null && ret.length == 32) {
          var chal = <int>[];
          for (var i = 0; i < ret.length; i += 2) {
            chal.add(int.parse(ret.substring(i, i + 2), radix: 16));
          }
          var digest = md5.convert([0, ...utf8.encode(pass), ...chal]);
          r = await _cmd(['/login', '=name=$user', '=response=00$digest']);
        }
      }
    } catch (e) {
      close();
      rethrow;
    }
  }

  void _onError(Object e) {
    for (var c in _queue) {
      if (!c.isCompleted) c.completeError(e);
    }
    _queue.clear();
  }

  void _onData(Uint8List data) {
    _buf.addAll(data);
    while (true) {
      var word = _readWord();
      if (word == null) break;
      if (word.isEmpty) {
        var s = _sentence;
        _sentence = [];
        if (_queue.isNotEmpty) {
          _queue.removeAt(0).complete(s);
        } else {
          _ready.add(s);
        }
      } else {
        _sentence.add(word);
      }
    }
  }

  String? _readWord() {
    if (_buf.isEmpty) return null;
    var b = _buf[0];
    int len, n;
    if (b < 0x80) {
      len = b;
      n = 1;
    } else if (b < 0xC0) {
      if (_buf.length < 2) return null;
      len = ((b & 0x3F) << 8) | _buf[1];
      n = 2;
    } else if (b < 0xE0) {
      if (_buf.length < 3) return null;
      len = ((b & 0x1F) << 16) | (_buf[1] << 8) | _buf[2];
      n = 3;
    } else if (b < 0xF0) {
      if (_buf.length < 4) return null;
      len = ((b & 0x0F) << 24) | (_buf[1] << 16) | (_buf[2] << 8) | _buf[3];
      n = 4;
    } else {
      if (_buf.length < 5) return null;
      len = (_buf[1] << 24) | (_buf[2] << 16) | (_buf[3] << 8) | _buf[4];
      n = 5;
    }
    if (_buf.length < n + len) return null;
    var bytes = _buf.sublist(n, n + len);
    _buf.removeRange(0, n + len);
    return utf8.decode(bytes, allowMalformed: true);
  }

  void _writeWord(String w) {
    var bytes = utf8.encode(w);
    var len = bytes.length;
    var head = <int>[];
    if (len < 0x80) {
      head = [len];
    } else if (len < 0x4000) {
      head = [(len >> 8) | 0x80, len & 0xFF];
    } else if (len < 0x200000) {
      head = [(len >> 16) | 0xC0, (len >> 8) & 0xFF, len & 0xFF];
    } else {
      head = [
        (len >> 24) | 0xE0,
        (len >> 16) & 0xFF,
        (len >> 8) & 0xFF,
        len & 0xFF
      ];
    }
    _s!.add([...head, ...bytes]);
  }

  Future<List<String>> _readSentence() async {
    if (_ready.isNotEmpty) return _ready.removeAt(0);
    var c = Completer<List<String>>();
    _queue.add(c);
    try {
      return await c.future.timeout(const Duration(seconds: 15));
    } catch (e) {
      _queue.remove(c);
      rethrow;
    }
  }

  Future<List<Map<String, String>>> _cmd(List<String> words) async {
    if (_s == null) throw Exception('Belum connect');
    for (var w in words) {
      _writeWord(w);
    }
    _writeWord('');
    await _s!.flush();
    var rows = <Map<String, String>>[];
    String? error;
    while (true) {
      var s = await _readSentence();
      if (s.isEmpty) continue;
      if (s[0] == '!re') {
        var row = <String, String>{};
        for (var w in s.skip(1)) {
          if (w.startsWith('=')) {
            var i = w.indexOf('=', 1);
            if (i > 0) row[w.substring(1, i)] = w.substring(i + 1);
          }
        }
        rows.add(row);
      } else if (s[0] == '!trap' || s[0] == '!fatal') {
        // Jangan langsung throw, tunggu !done dulu biar
        // sisa balasan nggak nyangkut ke perintah berikutnya
        error = s.skip(1).join(' ');
        if (s[0] == '!fatal') throw Exception(error);
      } else if (s[0] == '!done') {
        if (error != null) throw Exception(error);
        for (var w in s.skip(1)) {
          if (w.startsWith('=ret=')) rows.add({'ret': w.substring(5)});
        }
        return rows;
      }
    }
  }

  // Contoh: command('/system/resource/print')
  // Hasilnya list map, kuncinya sama seperti REST:
  // uptime, version, cpu-load, free-memory, dll
  Future<List<Map<String, String>>> command(String path,
      [List<String> args = const []]) {
    return _cmd([path, ...args]);
  }

  void close() {
    _s?.destroy();
    _s = null;
  }
}
