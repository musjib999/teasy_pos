import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'teasypay.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  TeasyPay.listenProfileDownloadProgress((msg) {
    debugPrint('TeasyPay profile: $msg');
  });
  runApp(const TeasyPosApp());
}

class TeasyPosApp extends StatefulWidget {
  const TeasyPosApp({super.key});

  @override
  State<TeasyPosApp> createState() => _TeasyPosAppState();
}

class _TeasyPosAppState extends State<TeasyPosApp> with WidgetsBindingObserver {
  static const _devices = ['topwise', 'blumen', 'urovo'];

  String _device = 'topwise';
  bool _ready = false;
  String? _bootstrapError;
  final _passcodeController = TextEditingController();
  final _amountController = TextEditingController(text: '10.00');
  String _profileStatus = '';
  Map<String, dynamic> _terminalInfo = {};
  List<Map<String, dynamic>> _history = [];
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _bootstrap();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _passcodeController.dispose();
    _amountController.dispose();
    super.dispose();
  }

  Future<void> _bootstrap() async {
    if (!kIsWeb && Platform.isAndroid) {
      setState(() {
        _ready = false;
        _bootstrapError = null;
      });
      try {
        await TeasyPay.init(_device);
        if (_device == 'urovo') {
          await TeasyPay.ensureUrovoStorage();
        }
        setState(() {
          _ready = true;
          _bootstrapError = null;
        });
        await _refreshTerminalAndHistory();
      } on TeasyPayException catch (e) {
        setState(() {
          _ready = false;
          _bootstrapError = e.message;
        });
      } catch (e) {
        setState(() {
          _ready = false;
          _bootstrapError = e.toString();
        });
      }
    } else {
      setState(() {
        _ready = false;
        _bootstrapError = 'TeasyPay runs on Android POS hardware only.';
      });
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && _device == 'urovo') {
      TeasyPay.ensureUrovoStorage().then((granted) {
        if (granted) TeasyPay.init('urovo').then((_) => _refreshTerminalAndHistory());
      });
    }
  }

  Future<void> _refreshTerminalAndHistory() async {
    if (!_ready || !Platform.isAndroid) return;
    try {
      final info = await TeasyPay.getTerminalInfo();
      final tx = await TeasyPay.getTransactions();
      if (mounted) {
        setState(() {
          _terminalInfo = info;
          _history = tx;
        });
      }
    } catch (e) {
      debugPrint('refresh: $e');
    }
  }

  Future<void> _downloadProfile() async {
    final code = _passcodeController.text.trim();
    if (code.isEmpty) {
      _snack('Enter operator passcode');
      return;
    }
    setState(() {
      _busy = true;
      _profileStatus = 'Starting…';
    });
    try {
      await TeasyPay.downloadProfile(code);
      if (mounted) {
        setState(() => _profileStatus = 'Complete');
        _snack('Profile download complete');
        await _refreshTerminalAndHistory();
      }
    } on TeasyPayException catch (e) {
      if (mounted) {
        setState(() => _profileStatus = 'Failed: ${e.message}');
        _snack(e.message);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _pay() async {
    final raw = _amountController.text.trim().replaceAll(',', '');
    final amount = double.tryParse(raw);
    if (amount == null || amount <= 0) {
      _snack('Enter a valid amount (Naira)');
      return;
    }
    setState(() => _busy = true);
    try {
      final r = await TeasyPay.startTransaction(amount);
      if (!mounted) return;
      final msg = r.approved
          ? 'Approved — RRN ${r.rrn} (auth ${r.authCode})'
          : 'Declined ${r.responseCode}: ${r.responseMessage}';
      _snack(msg);
      await _refreshTerminalAndHistory();
    } on TeasyPayException catch (e) {
      if (mounted) _snack(e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _snack(String message) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Teasy POS',
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF01355A)),
        useMaterial3: true,
      ),
      home: Scaffold(
        appBar: AppBar(
          title: const Text('Teasy POS'),
          actions: [
            IconButton(
              icon: const Icon(Icons.refresh),
              onPressed: _busy ? null : _refreshTerminalAndHistory,
            ),
          ],
        ),
        body: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            if (!kIsWeb && Platform.isAndroid) ...[
              DropdownButtonFormField<String>(
                key: ValueKey<String>(_device),
                initialValue: _device,
                decoration: const InputDecoration(
                  labelText: 'Terminal type',
                  border: OutlineInputBorder(),
                ),
                items: _devices
                    .map((d) => DropdownMenuItem(value: d, child: Text(d)))
                    .toList(),
                onChanged: _busy
                    ? null
                    : (v) {
                        if (v == null) return;
                        setState(() => _device = v);
                        _bootstrap();
                      },
              ),
              const SizedBox(height: 12),
            ],
            if (_bootstrapError != null)
              Card(
                color: Theme.of(context).colorScheme.errorContainer,
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Text(_bootstrapError!),
                ),
              ),
            if (!_ready && _bootstrapError == null && Platform.isAndroid)
              const Center(child: Padding(padding: EdgeInsets.all(24), child: CircularProgressIndicator())),
            if (_ready) ...[
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Terminal', style: Theme.of(context).textTheme.titleSmall),
                      const SizedBox(height: 8),
                      Text('TID: ${_terminalInfo['tid'] ?? '—'}'),
                      Text('MID: ${_terminalInfo['mid'] ?? '—'}'),
                      Text('Merchant: ${_terminalInfo['merchantName'] ?? '—'}'),
                      Text('Serial: ${_terminalInfo['serial'] ?? '—'}'),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Text('Profile download', style: Theme.of(context).textTheme.titleMedium),
              const SizedBox(height: 8),
              TextField(
                controller: _passcodeController,
                decoration: const InputDecoration(
                  labelText: 'Operator passcode',
                  border: OutlineInputBorder(),
                ),
                obscureText: true,
                enabled: !_busy,
              ),
              const SizedBox(height: 8),
              if (_profileStatus.isNotEmpty) Text(_profileStatus),
              const SizedBox(height: 8),
              FilledButton(
                onPressed: _busy ? null : _downloadProfile,
                child: const Text('Download profile'),
              ),
              const SizedBox(height: 24),
              Text('Transaction', style: Theme.of(context).textTheme.titleMedium),
              const SizedBox(height: 8),
              TextField(
                controller: _amountController,
                decoration: const InputDecoration(
                  labelText: 'Amount (₦)',
                  border: OutlineInputBorder(),
                ),
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                enabled: !_busy,
              ),
              const SizedBox(height: 12),
              FilledButton(
                onPressed: _busy ? null : _pay,
                child: const Text('Start transaction'),
              ),
              const SizedBox(height: 24),
              Text('Local history', style: Theme.of(context).textTheme.titleMedium),
              const SizedBox(height: 8),
              if (_history.isEmpty)
                const Text('No saved transactions yet.')
              else
                ..._history.take(20).map(
                      (t) => ListTile(
                        dense: true,
                        title: Text('₦${t['amount'] ?? ''} · ${t['responseCode'] ?? ''}'),
                        subtitle: Text(
                          '${t['date'] ?? ''} · RRN ${t['rrn'] ?? ''} · ${t['entryMode'] ?? ''}',
                        ),
                      ),
                    ),
            ],
          ],
        ),
      ),
    );
  }
}
