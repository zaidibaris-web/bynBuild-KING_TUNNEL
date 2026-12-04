import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_v2ray/flutter_v2ray.dart';
import 'package:share_plus/share_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

const ch = MethodChannel('mytunnel/vpn');
void Function(V2RayStatus)? v2Listener;
final FlutterV2ray v2 =
    FlutterV2ray(onStatusChanged: (s) => v2Listener?.call(s));

const telegramUrl = 'https://t.me/ZAIDIOFFCIEL_FREE';

Future<void> openLink(String url) async {
  try {
    await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
  } catch (_) {}
}

void main() => runApp(const App());

class App extends StatelessWidget {
  const App({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
        debugShowCheckedModeBanner: false,
        title: 'My Tunnel',
        theme: ThemeData(
            useMaterial3: true,
            colorSchemeSeed: const Color(0xFF1FA37A),
            brightness: Brightness.dark),
        builder: (c, w) =>
            Directionality(textDirection: TextDirection.rtl, child: w!),
        home: const Home(),
      );
}

class Server {
  String name;
  String config;
  String type; // wg | v2
  bool locked;
  Server(this.name, this.config, [this.type = 'wg', this.locked = false]);
  Map<String, dynamic> toJson() =>
      {'n': name, 'c': config, 't': type, 'l': locked};
  factory Server.fromJson(Map<String, dynamic> j) => Server(
      j['n'] as String,
      j['c'] as String,
      (j['t'] as String?) ?? 'wg',
      (j['l'] as bool?) ?? false);
  bool get isV2 => type == 'v2';
  String get endpoint => locked
      ? 'محمي 🔒'
      : isV2
      ? 'V2Ray • ${config.split('://').first.toUpperCase()}'
      : (RegExp(r'Endpoint\s*=\s*(\S+)').firstMatch(config)?.group(1) ?? '');
}

String fmt(int b) {
  const u = ['B', 'KB', 'MB', 'GB', 'TB'];
  double v = b.toDouble();
  int i = 0;
  while (v >= 1024 && i < 4) {
    v /= 1024;
    i++;
  }
  return '${v.toStringAsFixed(i == 0 ? 0 : 2)} ${u[i]}';
}

class Home extends StatefulWidget {
  const Home({super.key});
  @override
  State<Home> createState() => _HomeState();
}

class _HomeState extends State<Home> {
  List<Server> servers = [];
  int sel = 0;
  bool connected = false, busy = false;
  String? active; // wg | v2
  Completer<bool>? v2c;
  int rx = 0, tx = 0, rxSpeed = 0, txSpeed = 0;
  DateTime? start;
  Timer? timer;
  SharedPreferences? prefs;

  @override
  void initState() {
    super.initState();
    v2Listener = onV2;
    init();
    timer = Timer.periodic(const Duration(seconds: 1), (_) => tick());
  }

  @override
  void dispose() {
    timer?.cancel();
    v2Listener = null;
    super.dispose();
  }

  Future<void> init() async {
    prefs = await SharedPreferences.getInstance();
    final raw = prefs!.getString('servers');
    if (raw != null) {
      try {
        servers = (jsonDecode(raw) as List)
            .map((e) => Server.fromJson(Map<String, dynamic>.from(e as Map)))
            .toList();
      } catch (_) {}
    }
    sel = prefs!.getInt('sel') ?? 0;
    if (sel >= servers.length) sel = 0;
    try {
      await v2.initializeV2Ray();
    } catch (_) {}
    try {
      connected = await ch.invokeMethod<bool>('status') ?? false;
      if (connected) {
        start = DateTime.now();
        active = 'wg';
      }
    } catch (_) {}
    if (mounted) setState(() {});
  }

  void onV2(V2RayStatus s) {
    if (!mounted) return;
    if (s.state == 'CONNECTED') {
      final c = v2c;
      if (c != null && !c.isCompleted) c.complete(true);
      setState(() {
        if (active == null) {
          active = 'v2';
          connected = true;
          start ??= DateTime.now();
        }
        if (active == 'v2') {
          rx = s.download;
          tx = s.upload;
          rxSpeed = s.downloadSpeed;
          txSpeed = s.uploadSpeed;
        }
      });
    } else if (s.state == 'DISCONNECTED' && active == 'v2') {
      setState(() {
        connected = false;
        active = null;
        start = null;
        rxSpeed = 0;
        txSpeed = 0;
      });
    }
  }

  void save() {
    prefs?.setString(
        'servers', jsonEncode(servers.map((e) => e.toJson()).toList()));
    prefs?.setInt('sel', sel);
  }

  String hashPin(String p) =>
      sha256.convert(utf8.encode('mytunnel:$p')).toString();

  Future<String?> pinDialog(String title) {
    final c = TextEditingController();
    return showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: TextField(
          controller: c,
          autofocus: true,
          obscureText: true,
          keyboardType: TextInputType.number,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
          maxLength: 8,
          textAlign: TextAlign.center,
          decoration: const InputDecoration(hintText: '••••'),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('إلغاء')),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, c.text),
              child: const Text('تأكيد')),
        ],
      ),
    );
  }

  Future<bool> verifyPin() async {
    final saved = prefs?.getString('pin');
    if (saved == null) return true;
    final p = await pinDialog('أدخل الرمز السري');
    if (p == null) return false;
    if (hashPin(p) == saved) return true;
    msg('الرمز غير صحيح');
    return false;
  }

  Future<bool> createPin() async {
    final a = await pinDialog('أنشئ رمزًا سريًا (4 أرقام على الأقل)');
    if (a == null) return false;
    if (a.length < 4) {
      msg('الرمز قصير جدًا');
      return false;
    }
    final b = await pinDialog('أعد إدخال الرمز');
    if (b == null) return false;
    if (b != a) {
      msg('الرمزان غير متطابقين');
      return false;
    }
    await prefs?.setString('pin', hashPin(a));
    return true;
  }

  Future<bool> gate(int i) async => !servers[i].locked || await verifyPin();

  Future<void> toggleLock(int i) async {
    final s = servers[i];
    if (s.locked) {
      if (!await verifyPin()) return;
      setState(() => s.locked = false);
      msg('تم إلغاء حماية السيرفر');
    } else {
      if (prefs?.getString('pin') == null && !await createPin()) return;
      setState(() => s.locked = true);
      msg('تم حماية السيرفر');
    }
    save();
  }

  Future<void> shareServer(int i) async {
    if (!await gate(i)) return;
    final s = servers[i];
    try {
      if (s.isV2) {
        await Share.share(s.config, subject: s.name);
      } else {
        final safe = s.name.replaceAll(RegExp(r'[^\w\-]+'), '_');
        final f = File(
            '${Directory.systemTemp.path}/${safe.isEmpty ? 'server' : safe}.conf');
        await f.writeAsString(s.config);
        await Share.shareXFiles([XFile(f.path)], subject: s.name);
      }
    } catch (_) {
      msg('تعذّرت المشاركة');
    }
  }

  void msg(String t) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(t)));
  }

  Future<void> tick() async {
    if (!connected || busy || active != 'wg') return;
    try {
      final m = Map<String, dynamic>.from(await ch.invokeMethod('stats') as Map);
      final nrx = (m['rx'] as num).toInt();
      final ntx = (m['tx'] as num).toInt();
      if (!mounted) return;
      setState(() {
        if (m['up'] != true) {
          connected = false;
          start = null;
          rxSpeed = 0;
          txSpeed = 0;
        } else {
          rxSpeed = nrx >= rx ? nrx - rx : 0;
          txSpeed = ntx >= tx ? ntx - tx : 0;
          rx = nrx;
          tx = ntx;
        }
      });
    } catch (_) {}
  }

  Future<bool> hasInternet() async {
    try {
      final r = await InternetAddress.lookup('google.com')
          .timeout(const Duration(seconds: 5));
      return r.isNotEmpty;
    } catch (_) {
      return false;
    }
  }

  Future<void> toggle() async {
    if (busy) return;
    setState(() => busy = true);
    try {
      if (connected) {
        if (active == 'v2') {
          v2.stopV2Ray();
        } else {
          await ch.invokeMethod('disconnect');
        }
        connected = false;
        active = null;
        start = null;
        rxSpeed = 0;
        txSpeed = 0;
      } else {
        if (servers.isEmpty) {
          msg('أضف سيرفر أولاً');
          return;
        }
        if (!await hasInternet()) {
          msg('لا يوجد اتصال بالإنترنت');
          return;
        }
        final s = servers[sel];
        if (s.isV2) {
          final p = FlutterV2ray.parseFromURL(s.config);
          if (!await v2.requestPermission()) {
            msg('تم رفض إذن VPN');
            return;
          }
          v2c = Completer<bool>();
          v2.startV2Ray(
            remark: p.remark,
            config: p.getFullConfiguration(),
            blockedApps: null,
            bypassSubnets: null,
            proxyOnly: false,
          );
          final ok = await v2c!.future
              .timeout(const Duration(seconds: 20), onTimeout: () => false);
          if (!ok) {
            v2.stopV2Ray();
            msg('فشل الاتصال بالسيرفر');
            return;
          }
          active = 'v2';
        } else {
          await ch.invokeMethod('connect', s.config);
          active = 'wg';
        }
        connected = true;
        start = DateTime.now();
        rx = 0;
        tx = 0;
      }
    } on PlatformException catch (e) {
      msg(e.message ?? 'حدث خطأ');
    } catch (e) {
      msg('حدث خطأ: $e');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> add() async {
    final t = await showModalBottomSheet<String>(
        context: context,
        builder: (c) => SafeArea(
                child: Column(mainAxisSize: MainAxisSize.min, children: [
              ListTile(
                  leading: const Icon(Icons.vpn_key),
                  title: const Text('WireGuard'),
                  onTap: () => Navigator.pop(c, 'wg')),
              ListTile(
                  leading: const Icon(Icons.cloud),
                  title: const Text('V2Ray عبر Cloudflare (إدخال يدوي)'),
                  onTap: () => Navigator.pop(c, 'cf')),
              ListTile(
                  leading: const Icon(Icons.link),
                  title: const Text('V2Ray من رابط (vmess / vless / trojan)'),
                  onTap: () => Navigator.pop(c, 'v2')),
            ])));
    if (t == 'wg') edit();
    if (t == 'v2') editV2();
    if (t == 'cf') addCf();
  }

  Future<void> addCf() async {
    final r = await Navigator.push<Server>(
        context, MaterialPageRoute(builder: (_) => const CfPage()));
    if (r == null) return;
    setState(() {
      servers.add(r);
      if (!connected) sel = servers.length - 1;
    });
    save();
  }

  Future<void> editV2([int? i]) async {
    if (connected && i != null && i == sel) {
      msg('افصل الاتصال أولاً');
      return;
    }
    final r = await Navigator.push<List<Server>>(
        context,
        MaterialPageRoute(
            builder: (_) => V2Page(server: i == null ? null : servers[i])));
    if (r == null || r.isEmpty) return;
    setState(() {
      if (i == null) {
        servers.addAll(r);
        if (!connected) sel = servers.length - 1;
      } else {
        r.first.locked = servers[i].locked;
        servers[i] = r.first;
      }
    });
    save();
  }

  Future<void> edit([int? i]) async {
    if (connected && i != null && i == sel) {
      msg('افصل الاتصال أولاً');
      return;
    }
    if (i != null && !await gate(i)) return;
    if (i != null && servers[i].isV2) {
      editV2(i);
      return;
    }
    final r = await Navigator.push<Server>(
        context,
        MaterialPageRoute(
            builder: (_) => EditPage(server: i == null ? null : servers[i])));
    if (r == null) return;
    setState(() {
      if (i == null) {
        servers.add(r);
        if (!connected) sel = servers.length - 1;
      } else {
        r.locked = servers[i].locked;
        servers[i] = r;
      }
    });
    save();
  }

  Future<void> remove(int i) async {
    if (connected && i == sel) {
      msg('افصل الاتصال أولاً');
      return;
    }
    if (!await gate(i)) return;
    final ok = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
              title: const Text('حذف السيرفر'),
              content: Text('هل تريد حذف "${servers[i].name}"؟'),
              actions: [
                TextButton(
                    onPressed: () => Navigator.pop(c, false),
                    child: const Text('إلغاء')),
                FilledButton(
                    onPressed: () => Navigator.pop(c, true),
                    child: const Text('حذف')),
              ],
            ));
    if (ok != true) return;
    setState(() {
      servers.removeAt(i);
      if (i < sel) sel--;
      if (sel >= servers.length) sel = servers.isEmpty ? 0 : servers.length - 1;
    });
    save();
  }

  String dur() {
    if (start == null) return '00:00:00';
    final d = DateTime.now().difference(start!);
    String t(int n) => n.toString().padLeft(2, '0');
    return '${t(d.inHours)}:${t(d.inMinutes % 60)}:${t(d.inSeconds % 60)}';
  }

  Widget statCard(IconData icon, String title, int total, int speed) => Expanded(
        child: Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(children: [
              Icon(icon, color: Theme.of(context).colorScheme.primary),
              const SizedBox(height: 6),
              Text(title),
              const SizedBox(height: 4),
              Text(fmt(total),
                  style: const TextStyle(
                      fontSize: 18, fontWeight: FontWeight.bold)),
              Text('${fmt(speed)}/s',
                  style: const TextStyle(fontSize: 12, color: Colors.grey)),
            ]),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final color = connected ? cs.primary : Colors.grey;
    return Scaffold(
      appBar: AppBar(title: const Text('My Tunnel'), centerTitle: true),
      drawer: Drawer(
        child: SafeArea(
          child: Column(children: [
            DrawerHeader(
              margin: EdgeInsets.zero,
              decoration: BoxDecoration(color: cs.primaryContainer.withOpacity(0.35)),
              child: Center(
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  Icon(Icons.vpn_lock, size: 56, color: cs.primary),
                  const SizedBox(height: 10),
                  const Text('My Tunnel',
                      style:
                          TextStyle(fontSize: 22, fontWeight: FontWeight.bold)),
                ]),
              ),
            ),
            ListTile(
              leading: Icon(Icons.send, color: cs.primary),
              title: const Text('قناة تليجرام'),
              subtitle: const Text('@ZAIDIOFFCIEL_FREE',
                  textDirection: TextDirection.ltr,
                  textAlign: TextAlign.right),
              onTap: () {
                Navigator.pop(context);
                openLink(telegramUrl);
              },
            ),
          ]),
        ),
      ),
      floatingActionButton: FloatingActionButton.extended(
          onPressed: add,
          icon: const Icon(Icons.add),
          label: const Text('إضافة سيرفر')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 90),
        children: [
          const SizedBox(height: 12),
          Center(
            child: InkWell(
              customBorder: const CircleBorder(),
              onTap: toggle,
              child: Container(
                width: 150,
                height: 150,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(color: color, width: 5),
                  color: color.withOpacity(0.12),
                ),
                child: busy
                    ? const Center(child: CircularProgressIndicator())
                    : Icon(Icons.power_settings_new, size: 72, color: color),
              ),
            ),
          ),
          const SizedBox(height: 14),
          Center(
              child: Text(connected ? 'متصل' : 'غير متصل',
                  style: TextStyle(
                      fontSize: 22, fontWeight: FontWeight.bold, color: color))),
          Center(
              child: Text(
                  connected
                      ? dur()
                      : (servers.isEmpty
                          ? 'لا يوجد سيرفرات'
                          : servers[sel].name),
                  style: const TextStyle(fontSize: 16, color: Colors.grey))),
          const SizedBox(height: 16),
          Row(children: [
            statCard(Icons.arrow_downward, 'تحميل', rx, rxSpeed),
            statCard(Icons.arrow_upward, 'رفع', tx, txSpeed),
          ]),
          const SizedBox(height: 12),
          const Text('السيرفرات',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
          const SizedBox(height: 6),
          if (servers.isEmpty)
            const Padding(
                padding: EdgeInsets.all(24),
                child: Center(child: Text('اضغط "إضافة سيرفر" لإضافة سيرفرك')))
          else
            for (int i = 0; i < servers.length; i++)
              Card(
                color: i == sel ? cs.primaryContainer.withOpacity(0.35) : null,
                child: ListTile(
                  leading: Icon(
                      i == sel ? Icons.check_circle : Icons.circle_outlined,
                      color: i == sel ? cs.primary : null),
                  title: Text(servers[i].name),
                  subtitle: Text(servers[i].endpoint,
                      textDirection: TextDirection.ltr,
                      textAlign: TextAlign.right),
                  onTap: () {
                    if (connected) {
                      msg('افصل الاتصال أولاً');
                      return;
                    }
                    setState(() => sel = i);
                    save();
                  },
                  trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                    IconButton(
                        visualDensity: VisualDensity.compact,
                        icon: const Icon(Icons.edit),
                        onPressed: () => edit(i)),
                    IconButton(
                        visualDensity: VisualDensity.compact,
                        icon: const Icon(Icons.delete),
                        onPressed: () => remove(i)),
                    PopupMenuButton<String>(
                      onSelected: (v) =>
                          v == 'share' ? shareServer(i) : toggleLock(i),
                      itemBuilder: (_) => [
                        const PopupMenuItem(
                            value: 'share',
                            child: ListTile(
                                leading: Icon(Icons.share),
                                title: Text('مشاركة'))),
                        PopupMenuItem(
                            value: 'lock',
                            child: ListTile(
                                leading: Icon(servers[i].locked
                                    ? Icons.lock_open
                                    : Icons.lock),
                                title: Text(servers[i].locked
                                    ? 'إلغاء الحماية'
                                    : 'حماية السيرفر'))),
                      ],
                    ),
                  ]),
                ),
              ),
        ],
      ),
    );
  }
}

class EditPage extends StatefulWidget {
  final Server? server;
  const EditPage({super.key, this.server});
  @override
  State<EditPage> createState() => _EditPageState();
}

class _EditPageState extends State<EditPage> {
  final formKey = GlobalKey<FormState>();
  final name = TextEditingController();
  final f = <String, TextEditingController>{
    'privatekey': TextEditingController(),
    'address': TextEditingController(),
    'dns': TextEditingController(text: '1.1.1.1'),
    'publickey': TextEditingController(),
    'presharedkey': TextEditingController(),
    'endpoint': TextEditingController(),
    'allowedips': TextEditingController(text: '0.0.0.0/0, ::/0'),
  };
  static final keyRe = RegExp(r'^[A-Za-z0-9+/]{43}=$');

  @override
  void initState() {
    super.initState();
    final s = widget.server;
    if (s != null) {
      name.text = s.name;
      parse(s.config);
    }
  }

  void parse(String t) {
    for (final raw in t.split('\n')) {
      final l = raw.trim();
      if (l.isEmpty || l.startsWith('#') || l.startsWith('[')) continue;
      final i = l.indexOf('=');
      if (i < 0) continue;
      final k = l.substring(0, i).trim().toLowerCase();
      final v = l.substring(i + 1).trim();
      if (f.containsKey(k)) f[k]!.text = v;
    }
  }

  Future<void> paste() async {
    final d = await Clipboard.getData('text/plain');
    final t = d?.text;
    if (!mounted) return;
    if (t == null || !t.contains('[Interface]')) {
      ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('الحافظة لا تحتوي إعداد WireGuard')));
      return;
    }
    setState(() => parse(t));
  }

  void save() {
    if (!formKey.currentState!.validate()) return;
    String g(String k) => f[k]!.text.trim();
    final b = StringBuffer()
      ..writeln('[Interface]')
      ..writeln('PrivateKey = ${g('privatekey')}')
      ..writeln('Address = ${g('address')}');
    if (g('dns').isNotEmpty) b.writeln('DNS = ${g('dns')}');
    b
      ..writeln()
      ..writeln('[Peer]')
      ..writeln('PublicKey = ${g('publickey')}');
    if (g('presharedkey').isNotEmpty) {
      b.writeln('PresharedKey = ${g('presharedkey')}');
    }
    b
      ..writeln('Endpoint = ${g('endpoint')}')
      ..writeln('AllowedIPs = ${g('allowedips')}')
      ..writeln('PersistentKeepalive = 25');
    Navigator.pop(context, Server(name.text.trim(), b.toString()));
  }

  Widget field(String k, String label,
      {bool req = true, bool key = false, String? hint}) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: TextFormField(
        controller: f[k],
        textDirection: TextDirection.ltr,
        decoration: InputDecoration(
            labelText: label, hintText: hint, border: const OutlineInputBorder()),
        validator: (v) {
          final t = (v ?? '').trim();
          if (t.isEmpty) return req ? 'مطلوب' : null;
          if (key && !keyRe.hasMatch(t)) return 'مفتاح غير صالح';
          if (k == 'endpoint' && !t.contains(':')) return 'الصيغة host:port';
          return null;
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
          title: Text(widget.server == null ? 'إضافة سيرفر' : 'تعديل السيرفر')),
      body: Form(
        key: formKey,
        child: ListView(padding: const EdgeInsets.all(16), children: [
          OutlinedButton.icon(
              onPressed: paste,
              icon: const Icon(Icons.paste),
              label: const Text('لصق إعداد كامل من الحافظة')),
          const SizedBox(height: 14),
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: TextFormField(
              controller: name,
              decoration: const InputDecoration(
                  labelText: 'اسم السيرفر', border: OutlineInputBorder()),
              validator: (v) =>
                  (v ?? '').trim().isEmpty ? 'مطلوب' : null,
            ),
          ),
          field('endpoint', 'عنوان السيرفر (Endpoint)', hint: '1.2.3.4:51820'),
          field('publickey', 'المفتاح العام للسيرفر (PublicKey)', key: true),
          field('privatekey', 'مفتاحك الخاص (PrivateKey)', key: true),
          field('address', 'عنوانك داخل الشبكة (Address)', hint: '10.0.0.2/32'),
          field('dns', 'DNS', req: false),
          field('presharedkey', 'PresharedKey (اختياري)', req: false, key: true),
          field('allowedips', 'AllowedIPs'),
          const SizedBox(height: 4),
          FilledButton.icon(
              onPressed: save,
              icon: const Icon(Icons.save),
              label: const Text('حفظ')),
        ]),
      ),
    );
  }
}

class V2Page extends StatefulWidget {
  final Server? server;
  const V2Page({super.key, this.server});
  @override
  State<V2Page> createState() => _V2PageState();
}

class _V2PageState extends State<V2Page> {
  final name = TextEditingController();
  final links = TextEditingController();
  String? err;
  int? delay;
  bool testing = false;
  static const schemes = ['vmess://', 'vless://', 'trojan://'];

  @override
  void initState() {
    super.initState();
    final s = widget.server;
    if (s != null) {
      name.text = s.name;
      links.text = s.config;
    }
  }

  List<String> get lines => links.text
      .split(RegExp(r'[\r\n]+'))
      .map((e) => e.trim())
      .where((e) => e.isNotEmpty)
      .toList();

  Future<void> paste() async {
    final d = await Clipboard.getData('text/plain');
    final t = d?.text;
    if (t == null || t.trim().isEmpty) {
      setState(() => err = 'الحافظة فارغة');
      return;
    }
    setState(() {
      links.text = t.trim();
      err = null;
    });
  }

  Future<void> test() async {
    final ls = lines;
    if (ls.isEmpty) {
      setState(() => err = 'الصق رابط السيرفر');
      return;
    }
    setState(() {
      testing = true;
      delay = null;
      err = null;
    });
    try {
      final p = FlutterV2ray.parseFromURL(ls.first);
      final int d = await v2.getServerDelay(config: p.getFullConfiguration());
      if (mounted) setState(() => delay = d);
    } catch (_) {
      if (mounted) setState(() => delay = -1);
    } finally {
      if (mounted) setState(() => testing = false);
    }
  }

  void save() {
    final ls = lines;
    if (ls.isEmpty) {
      setState(() => err = 'الصق رابط السيرفر');
      return;
    }
    final out = <Server>[];
    for (final l in ls) {
      if (!schemes.any((s) => l.toLowerCase().startsWith(s))) {
        setState(() => err = 'الرابط يجب أن يبدأ بـ vmess:// أو vless:// أو trojan://');
        return;
      }
      try {
        final p = FlutterV2ray.parseFromURL(l);
        p.getFullConfiguration();
        var n = (ls.length == 1 && name.text.trim().isNotEmpty)
            ? name.text.trim()
            : p.remark.trim();
        if (n.isEmpty) n = 'V2Ray';
        out.add(Server(n, l, 'v2'));
      } catch (_) {
        setState(() => err = 'رابط غير صالح');
        return;
      }
    }
    Navigator.pop(context, out);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
          title: Text(widget.server == null ? 'إضافة V2Ray' : 'تعديل V2Ray')),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        OutlinedButton.icon(
            onPressed: paste,
            icon: const Icon(Icons.paste),
            label: const Text('لصق الرابط من الحافظة')),
        const SizedBox(height: 14),
        TextField(
          controller: name,
          decoration: const InputDecoration(
              labelText: 'اسم السيرفر (اختياري)',
              border: OutlineInputBorder()),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: links,
          minLines: 4,
          maxLines: 8,
          textDirection: TextDirection.ltr,
          decoration: InputDecoration(
              labelText: 'رابط vmess:// أو vless:// أو trojan://',
              helperText: widget.server == null
                  ? 'يمكنك لصق عدة روابط، كل رابط في سطر'
                  : null,
              errorText: err,
              border: const OutlineInputBorder()),
        ),
        const SizedBox(height: 12),
        Row(children: [
          OutlinedButton.icon(
              onPressed: testing ? null : test,
              icon: testing
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.speed),
              label: const Text('اختبار التأخير')),
          const SizedBox(width: 12),
          if (delay != null)
            Text(delay! < 0 ? 'فشل' : '$delay ms',
                style: TextStyle(
                    color: delay! < 0 ? Colors.redAccent : Colors.greenAccent)),
        ]),
        const SizedBox(height: 16),
        FilledButton.icon(
            onPressed: save,
            icon: const Icon(Icons.save),
            label: const Text('حفظ')),
      ]),
    );
  }
}

class CfPage extends StatefulWidget {
  const CfPage({super.key});
  @override
  State<CfPage> createState() => _CfPageState();
}

class _CfPageState extends State<CfPage> {
  final formKey = GlobalKey<FormState>();
  String proto = 'vless';
  String net = 'ws';
  bool tls = true;
  final name = TextEditingController();
  final addr = TextEditingController();
  final port = TextEditingController(text: '443');
  final id = TextEditingController();
  final path = TextEditingController(text: '/');
  final host = TextEditingController();
  final sni = TextEditingController();
  String? err;
  static final uuidRe = RegExp(
      r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$');

  String buildLink() {
    final n = name.text.trim();
    final a = addr.text.trim();
    final p = port.text.trim();
    final i = id.text.trim();
    var pa = path.text.trim();
    if (pa.isEmpty) pa = '/';
    final h = (net != 'ws' || host.text.trim().isEmpty) ? a : host.text.trim();
    final s = sni.text.trim().isEmpty ? h : sni.text.trim();
    final sec = tls ? 'tls' : 'none';
    final tail = tls ? '&sni=${Uri.encodeComponent(s)}&fp=chrome' : '';
    final svc = pa.startsWith('/') ? pa.substring(1) : pa;
    final String q;
    if (net == 'grpc') {
      q = 'type=grpc&security=$sec&serviceName=${Uri.encodeComponent(svc)}&mode=gun$tail';
    } else if (net == 'tcp') {
      q = 'type=tcp&security=$sec&headerType=none$tail';
    } else {
      q = 'type=ws&security=$sec&path=${Uri.encodeComponent(pa)}&host=${Uri.encodeComponent(h)}$tail';
    }
    final tag = Uri.encodeComponent(n);
    if (proto == 'vless') return 'vless://$i@$a:$p?encryption=none&$q#$tag';
    if (proto == 'trojan') {
      return 'trojan://${Uri.encodeComponent(i)}@$a:$p?$q#$tag';
    }
    final j = {
      'v': '2',
      'ps': n,
      'add': a,
      'port': p,
      'id': i,
      'aid': '0',
      'scy': 'auto',
      'net': net,
      'type': net == 'grpc' ? 'gun' : 'none',
      'host': net == 'ws' ? h : '',
      'path': net == 'grpc' ? svc : (net == 'ws' ? pa : ''),
      'tls': tls ? 'tls' : '',
      'sni': tls ? s : '',
      'fp': tls ? 'chrome' : '',
    };
    return 'vmess://${base64.encode(utf8.encode(jsonEncode(j)))}';
  }

  void save() {
    if (!formKey.currentState!.validate()) return;
    final link = buildLink();
    try {
      FlutterV2ray.parseFromURL(link).getFullConfiguration();
    } catch (_) {
      setState(() => err = 'البيانات غير صالحة، راجع الحقول');
      return;
    }
    Navigator.pop(context, Server(name.text.trim(), link, 'v2'));
  }

  Widget tf(TextEditingController c, String label,
      {String? hint,
      bool req = true,
      TextInputType? type,
      String? Function(String)? extra}) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: TextFormField(
        controller: c,
        keyboardType: type,
        textDirection: TextDirection.ltr,
        decoration: InputDecoration(
            labelText: label, hintText: hint, border: const OutlineInputBorder()),
        validator: (v) {
          final t = (v ?? '').trim();
          if (t.isEmpty) return req ? 'مطلوب' : null;
          return extra?.call(t);
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('V2Ray عبر Cloudflare')),
      body: Form(
        key: formKey,
        child: ListView(padding: const EdgeInsets.all(16), children: [
          SegmentedButton<String>(
            segments: const [
              ButtonSegment(value: 'vless', label: Text('VLESS')),
              ButtonSegment(value: 'vmess', label: Text('VMess')),
              ButtonSegment(value: 'trojan', label: Text('Trojan')),
            ],
            selected: {proto},
            onSelectionChanged: (s) => setState(() => proto = s.first),
          ),
          const SizedBox(height: 10),
          SegmentedButton<String>(
            segments: const [
              ButtonSegment(value: 'ws', label: Text('WebSocket')),
              ButtonSegment(value: 'grpc', label: Text('gRPC')),
              ButtonSegment(value: 'tcp', label: Text('TCP')),
            ],
            selected: {net},
            onSelectionChanged: (s) => setState(() => net = s.first),
          ),
          const SizedBox(height: 14),
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: TextFormField(
              controller: name,
              decoration: const InputDecoration(
                  labelText: 'اسم السيرفر', border: OutlineInputBorder()),
              validator: (v) => (v ?? '').trim().isEmpty ? 'مطلوب' : null,
            ),
          ),
          tf(addr, 'العنوان (دومين Cloudflare أو IP)', hint: 'example.com'),
          tf(port, 'المنفذ (Port)', type: TextInputType.number, extra: (t) {
            final n = int.tryParse(t);
            return (n == null || n < 1 || n > 65535) ? 'منفذ غير صالح' : null;
          }),
          tf(id, proto == 'trojan' ? 'كلمة السر (Password)' : 'UUID',
              extra: (t) => proto != 'trojan' && !uuidRe.hasMatch(t)
                  ? 'UUID غير صالح'
                  : null),
          if (net == 'ws') tf(path, 'مسار WebSocket (Path)', hint: '/', req: false),
          if (net == 'grpc') tf(path, 'اسم الخدمة (serviceName)', req: false),
          if (net == 'ws') tf(host, 'Host (اتركه فارغًا ليأخذ العنوان)', req: false),
          SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('TLS'),
              subtitle: const Text('فعّله مع المنافذ 443 / 2053 / 2083 / 2087 / 2096 / 8443'),
              value: tls,
              onChanged: (v) => setState(() => tls = v)),
          if (tls) tf(sni, 'SNI (اتركه فارغًا ليأخذ Host)', req: false),
          if (err != null)
            Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text(err!, style: const TextStyle(color: Colors.redAccent))),
          FilledButton.icon(
              onPressed: save,
              icon: const Icon(Icons.save),
              label: const Text('حفظ')),
        ]),
      ),
    );
  }
}
