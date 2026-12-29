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

  List<Map<String, String>> servers = [
    {'name': 'mustikalink', 'ip': '103.76.109.143', 'port': '88', 'user': 'kontrol', 'pass': '', 'saved': '1'},
    {'name': 'cahaya.net', 'ip': '', 'port': '88', 'user': 'kontrol', 'pass': '', 'saved': '1'},
    {'name': 'erfanet', 'ip': '', 'port': '88', 'user': 'kontrol', 'pass': '', 'saved': '1'},
  ];
  int selected = 0;

  bool loading = false;
  bool showActive = false;
  bool showInactive = false;
  String status = 'Pilih MikroTik di atas';
  Map<String, dynamic>? resource;
  List<dynamic> active = [];
  List<dynamic> secrets = [];
  Map<String, int> putusCount = {};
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
     
