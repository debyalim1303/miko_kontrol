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
  final userCtrl = TextEditingController(text: 'app');
  String status = 'Belum connect';
  bool loading = false;
  bool online = false;

  String get host => ipCtrl.text.trim().split(':').first;
  int get port => int.tryParse(portCtrl.text.trim()) ?? 80;

  Future<void> connect() async {
    setState(() { loading = true; status = 'Mengecek MikroTik...'; });
    try {
      final socket = await Socket.connect(
        host, port,
        timeout: const Duration(seconds: 5),
      );
      socket.destroy();
      setState(() { online = true; status = 'MikroTik ONLINE'; });
    } catch (e) {
      setState(() { online = false; status = 'Tidak bisa connect. Cek IP / Port'; });
    }
    setState(() => loading = false);
  }

  Future<void> openWebFig() async {
    final url = Uri.parse('http://$host:$port');
    await launchUrl(url, mode: LaunchMode.externalApplication);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Miko Kontrol')),
      body: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Icon(
              online ? Icons.router : Icons.router_outlined,
              size: 80,
              color: online ? Colors.green : Colors.grey,
            ),
            const SizedBox(height: 10),
            Text(status, textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
            const SizedBox(height: 30),
            Row(
              children: [
                Expanded(
                  flex: 3,
                  child: TextField(
                    controller: ipCtrl,
                    decoration: const InputDecoration(
                      labelText: 'IP Publik MikroTik',
                      border: OutlineInputBorder(),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  flex: 1,
                  child: TextField(
                    controller: portCtrl,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: 'Port',
                      border: OutlineInputBorder(),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 15),
            TextField(
              controller: userCtrl,
              decoration: const InputDecoration(
                labelText: 'Username MikroTik',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 25),
            FilledButton(
              onPressed: loading ? null : connect,
              child: Text(loading ? 'Loading...' : 'CONNECT'),
            ),
            const SizedBox(height: 12),
            OutlinedButton(
              onPressed: openWebFig,
              child: const Text('BUKA WEBFIG MIKROTIK'),
            ),
          ],
        ),
      ),
    );
  }
}
