import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:video_player/video_player.dart';
import 'package:wakelock_plus/wakelock_plus.dart';
import 'package:webview_flutter/webview_flutter.dart';

typedef M = Map<String, dynamic>;
const _ch = MethodChannel('ytdlp');
const _white = TextStyle(color: Colors.white);
const _dim = Color(0xFF8E827B); // приглушений текст: читається і на світлій, і на темній темі

// ---------- SVG іконки ----------
const _ic = {
  'plus': 'M12 5v14M5 12h14',
  'search': 'M11 4a7 7 0 1 0 0 14 7 7 0 0 0 0-14zM21 21l-4.3-4.3',
  'trash': 'M4 7h16M10 11v6M14 11v6M6 7l1 13h10l1-13M9 7V4h6v3',
  'edit': 'M4 20h4L19 9l-4-4L4 16v4zM13 7l4 4',
  'folder': 'M3 6a2 2 0 0 1 2-2h4l2 3h8a2 2 0 0 1 2 2v9a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2V6z',
  'clock': 'M12 3a9 9 0 1 0 0 18 9 9 0 0 0 0-18zM12 7v5l3 2',
  'star': 'M12 3l2.7 5.6 6.1.9-4.4 4.3 1 6.1L12 17l-5.4 2.9 1-6.1L3.2 9.5l6.1-.9L12 3z',
  'user': 'M12 4a4 4 0 1 0 0 8 4 4 0 0 0 0-8zM4 21c0-4 4-6 8-6s8 2 8 6',
  'image': 'M4 5h16v14H4zM4 16l5-5 4 4 3-3 4 4M9 9h.01',
  'link': 'M10 14a4 4 0 0 0 5.7 0l3-3a4 4 0 0 0-5.7-5.7l-1 1M14 10a4 4 0 0 0-5.7 0l-3 3A4 4 0 0 0 11 18.7l1-1',
  'back': 'M15 18l-6-6 6-6',
  'sort': 'M4 6h16M7 12h10M10 18h4',
  'pin': 'M9 4h6l-1 6 3 3H7l3-3-1-6zM12 13v8',
  'book': 'M5 4h10a4 4 0 0 1 4 4v12H9a4 4 0 0 1-4-4V4zM9 4v12',
  'video': 'M3 6h12v12H3zM15 10l6-3v10l-6-3',
  'x': 'M6 6l12 12M18 6L6 18',
  'globe': 'M12 3a9 9 0 1 0 0 18 9 9 0 0 0 0-18zM3 12h18M12 3c3 3 3 15 0 18M12 3c-3 3-3 15 0 18',
  'download': 'M12 4v11M7 11l5 5 5-5M5 20h14',
  'play': 'M7 4l13 8-13 8V4z',
  'pause': 'M8 5v14M16 5v14',
  'cart': 'M3 4h3l2 11h10l2-8H7M9 20h.01M17 20h.01',
  'forward': 'M9 6l6 6-6 6',
  'refresh': 'M20 11a8 8 0 1 0-2 5.5M20 4v7h-7',
  'minus': 'M5 12h14',
  'check': 'M5 12l5 5 9-10',
  'scale': 'M12 4v16M6 20h12M5 8h14M5 8l-2 6a3 3 0 0 0 6 0L7 8M19 8l-2 6a3 3 0 0 0 6 0l-2-6',
  'full': 'M4 9V4h5M20 9V4h-5M4 15v5h5M20 15v5h-5',
  'paste': 'M9 4h6v3H9zM7 5H5v15h14V5h-2',
};

class Ic extends StatelessWidget {
  final String n; final double s; final Color? c;
  const Ic(this.n, {super.key, this.s = 22, this.c});
  @override
  Widget build(BuildContext ctx) => SvgPicture.string(
        '<svg viewBox="0 0 24 24" fill="none" stroke="#000" stroke-width="1.9" stroke-linecap="round" stroke-linejoin="round"><path d="${_ic[n]}"/></svg>',
        width: s, height: s,
        colorFilter: ColorFilter.mode(c ?? IconTheme.of(ctx).color ?? Colors.black87, BlendMode.srcIn));
}

Widget ib(String n, VoidCallback f, {Color? c, String? tip}) =>
    IconButton(onPressed: f, tooltip: tip, icon: Ic(n, c: c));

// ---------- Дані ----------
class Db extends ChangeNotifier {
  List<M> folders = [], recipes = [], buy = [];
  String srv = '', lastClip = '';
  double fs = 16; // розмір шрифту опису
  int tm = 0; // тема: 0 авто, 1 світла, 2 темна
  late SharedPreferences _p;

  Future<void> load() async {
    _p = await SharedPreferences.getInstance();
    lastClip = _p.getString('lc') ?? '';
    final j = _p.getString('d');
    if (j == null) return;
    final m = jsonDecode(j);
    List<M> c(String k) => List<M>.from((m[k] ?? []).map((e) => M.from(e)));
    folders = c('f'); recipes = c('r'); buy = c('b'); srv = m['v'] ?? ''; fs = (m['fs'] ?? 16).toDouble(); tm = (m['tm'] ?? 0) as int;
    if (migrate()) _p.setString('d', _dump());
  }

  String _dump() => jsonEncode({'f': folders, 'r': recipes, 'b': buy, 'v': srv, 'fs': fs, 'tm': tm});
  void save() { _p.setString('d', _dump()); notifyListeners(); }
  String id() => DateTime.now().microsecondsSinceEpoch.toString();

  void rememberClip(String u) { lastClip = u; _p.setString('lc', u); }

  // Старі рецепти (з інгредієнтами, кроками, часом, фото) -> усе переходить в опис
  bool migrate() {
    var ch = false;
    String line(dynamic e) => '• ${'${e['q'] ?? ''} ${e['n']}'.trim()}';
    for (final r in recipes) {
      if (r.containsKey('ing') || r.containsKey('st') || r.containsKey('ph') || r.containsKey('m')) {
        ch = true;
        final ing = (r.remove('ing') as List?) ?? [];
        final st = '${r.remove('st') ?? ''}'.trim();
        final parts = <String>[if ('${r['d'] ?? ''}'.trim().isNotEmpty) '${r['d']}'.trim()];
        if (ing.isNotEmpty) parts.add('Інгредієнти:\n${ing.map(line).join('\n')}');
        if (st.isNotEmpty) parts.add('Приготування:\n$st');
        r['d'] = parts.join('\n\n');
        final ph = (r.remove('ph') as List?) ?? [];
        if (ph.isNotEmpty && r['cv'] == null) r['cv'] = ph.first;
        for (final k in ['m', 'sv', 'rt', 'cn']) { r.remove(k); }
      }
    }
    return ch;
  }

  void removeRecipe(M r) {
    for (final k in ['vf', 'cv']) {
      final p = '${r[k] ?? ''}';
      if (p.isNotEmpty) { try { File(p).deleteSync(); } catch (_) {} }
    }
    recipes.remove(r);
    save();
  }
}
final db = Db();

// ---------- Очистка тексту ----------
/// Прибирає #хештеги та зайві пробіли / порожні рядки.
String clean(String s) {
  s = s.replaceAll(RegExp(r'#[^\s#]+'), '');
  s = s.split('\n').map((l) => l.replaceAll(RegExp(r'[ \t\u00A0]+'), ' ').trim()).join('\n');
  s = s.replaceAll(RegExp(r'\n{3,}'), '\n\n');
  return s.trim();
}

String _firstLine(String s) => s.split('\n').firstWhere((x) => x.trim().isNotEmpty, orElse: () => '').trim();

/// Робить з довгого підпису (TikTok / Reels) короткий заголовок.
String shortTitle(String title, String desc) {
  var s = _firstLine(clean(title));
  if (s.isEmpty) s = _firstLine(desc);
  if (s.isEmpty) return 'Рецепт';
  if (s.length > 70) {
    final m = RegExp(r'^(.{15,70}?[.!?])(\s|$)').firstMatch(s);
    if (m != null) {
      s = m[1]!;
    } else {
      var c = s.substring(0, 70);
      final i = c.lastIndexOf(' ');
      if (i > 20) c = c.substring(0, i);
      s = '$c…';
    }
  }
  return s.replaceAll(RegExp(r'[\s\-–—|,:]+$'), '');
}

bool isVideoLink(String u) => RegExp(r'(youtu\.?be|tiktok|instagram|facebook|fb\.watch|fb\.com|vimeo|twitter\.com|x\.com|reddit)', caseSensitive: false).hasMatch(u);

String? urlIn(String s) => RegExp(r'https?://\S+').firstMatch(s)?[0];

Future<String?> pickVideoFile() async {
  final x = await ImagePicker().pickVideo(source: ImageSource.gallery);
  if (x == null) return null;
  final d = await getApplicationDocumentsDirectory();
  final p = '${d.path}/${db.id()}.mp4';
  await File(x.path).copy(p);
  return p;
}

Future<void> open(String u) async {
  final uri = Uri.tryParse(u.startsWith('http') ? u : 'https://$u');
  if (uri != null) await launchUrl(uri, mode: LaunchMode.externalApplication);
}

Future<String?> ask(BuildContext c, String title, {String init = ''}) {
  final t = TextEditingController(text: init);
  return showDialog<String>(context: c, builder: (_) => AlertDialog(
    title: Text(title),
    content: TextField(controller: t, autofocus: true, decoration: const InputDecoration(border: OutlineInputBorder())),
    actions: [TextButton(onPressed: () => Navigator.pop(c), child: const Text('Скасувати')),
      FilledButton(onPressed: () => Navigator.pop(c, t.text.trim()), child: const Text('Далі'))]));
}

Future<bool> confirm(BuildContext c, String q) async => await showDialog<bool>(context: c, builder: (_) => AlertDialog(
      title: Text(q),
      actions: [TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Ні')),
        FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Так, видалити'))])) ?? false;

// ---------- Додаток ----------
void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await db.load();
  runApp(const App());
}

class App extends StatelessWidget {
  const App({super.key});

  ThemeData mk(Brightness b) {
    final dark = b == Brightness.dark;
    final bg = dark ? const Color(0xFF1B1411) : const Color(0xFFFFF8F1);
    final card = dark ? const Color(0xFF2B211C) : Colors.white;
    return ThemeData(
      useMaterial3: true,
      colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFFC4562F), brightness: b, surface: bg),
      scaffoldBackgroundColor: bg,
      appBarTheme: AppBarTheme(backgroundColor: bg, scrolledUnderElevation: 0),
      cardTheme: CardThemeData(elevation: 0, color: card, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18))),
      inputDecorationTheme: InputDecorationTheme(border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)), filled: true, fillColor: card),
    );
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(listenable: db, builder: (_, __) => MaterialApp(
        title: 'Книга Рецептів',
        debugShowCheckedModeBanner: false,
        locale: const Locale('uk'),
        supportedLocales: const [Locale('uk')],
        localizationsDelegates: const [GlobalMaterialLocalizations.delegate, GlobalWidgetsLocalizations.delegate, GlobalCupertinoLocalizations.delegate],
        theme: mk(Brightness.light),
        darkTheme: mk(Brightness.dark),
        themeMode: db.tm == 1 ? ThemeMode.light : (db.tm == 2 ? ThemeMode.dark : ThemeMode.system),
        home: const Home(),
      ));
}

class Home extends StatefulWidget {
  const Home({super.key});
  @override
  State<Home> createState() => _HomeS();
}

class _HomeS extends State<Home> with WidgetsBindingObserver {
  int tab = 0;
  @override
  void initState() { super.initState(); WidgetsBinding.instance.addObserver(this); WidgetsBinding.instance.addPostFrameCallback((_) => checkShared()); }
  @override
  void dispose() { WidgetsBinding.instance.removeObserver(this); super.dispose(); }
  @override
  void didChangeAppLifecycleState(AppLifecycleState st) { if (st == AppLifecycleState.resumed) checkShared(); }

  // 1) «Поділитися» з YouTube/TikTok/Facebook -> імпорт стартує сам
  // 2) якщо в буфері обміну є посилання на відео — пропонуємо додати одним дотиком
  Future<void> checkShared() async {
    try {
      if (Platform.isAndroid) {
        final t = await _ch.invokeMethod<String>('shared');
        final sh = urlIn(t ?? '');
        if (sh != null && mounted) { importUrl(context, sh); return; }
      }
      final cb = (await Clipboard.getData(Clipboard.kTextPlain))?.text ?? '';
      final cl = urlIn(cb);
      if (cl == null || cl == db.lastClip || !isVideoLink(cl) || db.recipes.any((r) => r['v'] == cl) || !mounted) return;
      db.rememberClip(cl);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        duration: const Duration(seconds: 10),
        content: const Text('У буфері є посилання на відео'),
        action: SnackBarAction(label: 'Додати', onPressed: () => importUrl(context, cl))));
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        body: SafeArea(child: IndexedStack(index: tab, children: const [RecipesTab(), BrowserTab(), ShoppingList(), ProfileTab()])),
        bottomNavigationBar: NavigationBar(
          selectedIndex: tab,
          onDestinationSelected: (i) => setState(() => tab = i),
          destinations: const [
            NavigationDestination(icon: Ic('book'), label: 'Рецепти'),
            NavigationDestination(icon: Ic('globe'), label: 'Браузер'),
            NavigationDestination(icon: Ic('cart'), label: 'Покупки'),
            NavigationDestination(icon: Ic('user'), label: 'Профіль'),
          ],
        ),
      );
}

// ---------- Вкладка рецептів ----------
class RecipesTab extends StatefulWidget {
  const RecipesTab({super.key});
  @override
  State<RecipesTab> createState() => _RecipesTabS();
}

class _RecipesTabS extends State<RecipesTab> {
  String q = '', sort = 'new';
  String? folder;
  bool favOnly = false;

  void folderMenu(M f) => showModalBottomSheet(context: context, builder: (_) => SafeArea(child: Column(mainAxisSize: MainAxisSize.min, children: [
        ListTile(leading: const Ic('pin'), title: Text(f['pin'] == true ? 'Відкріпити' : 'Закріпити'), onTap: () { Navigator.pop(context); f['pin'] = !(f['pin'] == true); db.save(); }),
        ListTile(leading: const Ic('edit'), title: const Text('Перейменувати'), onTap: () async {
          Navigator.pop(context);
          final n = await ask(context, 'Назва папки', init: f['n']);
          if (n != null && n.isNotEmpty) { f['n'] = n; db.save(); }
        }),
        ListTile(leading: const Ic('trash'), title: const Text('Видалити папку'), onTap: () async {
          Navigator.pop(context);
          if (await confirm(context, 'Видалити папку і її рецепти?')) {
            for (final r in db.recipes.where((r) => r['f'] == f['id']).toList()) { db.removeRecipe(r); }
            db.folders.remove(f);
            if (folder == f['id']) folder = null;
            db.save();
          }
        }),
      ])));

  void addMenu() => showModalBottomSheet(context: context, builder: (_) => SafeArea(child: Column(mainAxisSize: MainAxisSize.min, children: [
        ListTile(leading: const Ic('paste'), title: const Text('За посиланням'), subtitle: const Text('YouTube, TikTok, Instagram, Facebook — відео й опис підтягнуться самі'), onTap: () { Navigator.pop(context); addByLink(); }),
        ListTile(leading: const Ic('edit'), title: const Text('Вручну, без посилання'), subtitle: const Text('Своя назва й опис, відео — з галереї телефону'), onTap: () { Navigator.pop(context); Navigator.push(context, MaterialPageRoute(builder: (_) => Edit(folder: folder))); }),
      ])));

  Future<void> addByLink() async {
    final t = (await Clipboard.getData(Clipboard.kTextPlain))?.text ?? '';
    final clip = urlIn(t) ?? '';
    if (!mounted) return;
    final u = await ask(context, 'Посилання на відео', init: clip);
    if (u != null && u.isNotEmpty && mounted) importUrl(context, u);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(listenable: db, builder: (_, __) {
        final list = db.recipes.where((r) {
          if (folder != null && r['f'] != folder) return false;
          if (favOnly && r['fav'] != true) return false;
          final s = q.toLowerCase();
          return s.isEmpty || '${r['t']} ${r['d']}'.toLowerCase().contains(s);
        }).toList();
        list.sort((a, b) => sort == 'az'
            ? '${a['t']}'.toLowerCase().compareTo('${b['t']}'.toLowerCase())
            : '${b['id']}'.compareTo('${a['id']}'));
        final fs = [...db.folders]..sort((a, b) => (b['pin'] == true ? 1 : 0) - (a['pin'] == true ? 1 : 0));
        return Scaffold(
          backgroundColor: Colors.transparent,
          floatingActionButton: FloatingActionButton.extended(
            icon: const Ic('plus', c: Colors.white), label: const Text('Додати'),
            onPressed: addMenu,
          ),
          body: Column(children: [
            Padding(padding: const EdgeInsets.fromLTRB(16, 12, 8, 4), child: Row(children: [
              Expanded(child: TextField(onChanged: (v) => setState(() => q = v), decoration: const InputDecoration(hintText: 'Пошук за назвою чи описом', prefixIcon: Padding(padding: EdgeInsets.all(12), child: Ic('search', s: 20))))),
              PopupMenuButton<String>(
                icon: const Ic('sort'), onSelected: (v) => setState(() => sort = v),
                itemBuilder: (_) => const [
                  PopupMenuItem(value: 'new', child: Text('Спочатку нові')),
                  PopupMenuItem(value: 'az', child: Text('За назвою')),
                ]),
            ])),
            SizedBox(height: 52, child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 12), children: [
              Padding(padding: const EdgeInsets.all(4), child: FilterChip(label: const Text('Усі'), selected: folder == null && !favOnly, onSelected: (_) => setState(() { folder = null; favOnly = false; }))),
              Padding(padding: const EdgeInsets.all(4), child: FilterChip(avatar: const Ic('star', s: 16), label: const Text('Улюблені'), selected: favOnly, onSelected: (v) => setState(() => favOnly = v))),
              Padding(padding: const EdgeInsets.all(4), child: ActionChip(avatar: const Ic('refresh', s: 16), label: const Text('Випадковий'), onPressed: () { if (db.recipes.isEmpty) return; final r = (db.recipes.toList()..shuffle()).first; Navigator.push(context, MaterialPageRoute(builder: (_) => Detail(r['id']))); })),
              Padding(padding: const EdgeInsets.all(4), child: ActionChip(avatar: const Ic('search', s: 16), label: const Text('З наявного'), onPressed: () async {
                final x = await ask(context, 'Що є вдома? (через кому)');
                if (x == null || x.isEmpty || !context.mounted) return;
                Navigator.push(context, MaterialPageRoute(builder: (_) => Fridge(x.toLowerCase().split(',').map((e) => e.trim()).where((e) => e.isNotEmpty).toList())));
              })),
              Padding(padding: const EdgeInsets.all(4), child: ActionChip(avatar: const Ic('scale', s: 16), label: const Text('Міри'), onPressed: () => showDialog(context: context, builder: (_) => const MeasureDlg()))),
              for (final f in fs)
                Padding(padding: const EdgeInsets.all(4), child: GestureDetector(
                  onLongPress: () => folderMenu(f),
                  child: FilterChip(avatar: f['pin'] == true ? const Ic('pin', s: 16) : null, label: Text(f['n']), selected: folder == f['id'], onSelected: (_) => setState(() => folder = folder == f['id'] ? null : f['id'])))),
              Padding(padding: const EdgeInsets.all(4), child: ActionChip(avatar: const Ic('plus', s: 16), label: const Text('Папка'), onPressed: () async {
                final n = await ask(context, 'Нова папка');
                if (n != null && n.isNotEmpty) { db.folders.add({'id': db.id(), 'n': n, 'pin': false}); db.save(); }
              })),
              Padding(padding: const EdgeInsets.all(4), child: ActionChip(avatar: const Ic('edit', s: 16), label: const Text('Вручну'), onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => Edit(folder: folder))))),
            ])),
            const Padding(padding: EdgeInsets.only(left: 18), child: Align(alignment: Alignment.centerLeft, child: Text('Утримуйте папку для керування', style: TextStyle(fontSize: 11, color: _dim)))),
            Expanded(child: list.isEmpty
                ? const Center(child: Padding(padding: EdgeInsets.all(32), child: Text('Рецептів ще немає.\nНатисніть «Додати»: вставте посилання на відео або створіть рецепт вручну. Можна й поділитися відео прямо в застосунок.', textAlign: TextAlign.center, style: TextStyle(color: _dim))))
                : ListView.builder(padding: const EdgeInsets.fromLTRB(16, 8, 16, 90), itemCount: list.length, itemBuilder: (_, i) => RecipeCard(list[i]))),
          ]),
        );
      });
}

class RecipeCard extends StatelessWidget {
  final M r;
  const RecipeCard(this.r, {super.key});
  @override
  Widget build(BuildContext context) {
    final cv = '${r['cv'] ?? ''}';
    final hasCover = cv.isNotEmpty && File(cv).existsSync();
    final hasVid = '${r['vf'] ?? ''}'.isNotEmpty;
    final d = '${r['d'] ?? ''}'.replaceAll(RegExp(r'\s+'), ' ').trim();
    return Card(margin: const EdgeInsets.only(bottom: 10), clipBehavior: Clip.antiAlias, child: InkWell(
      onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => Detail(r['id']))),
      child: Row(children: [
        SizedBox(width: 96, height: 96, child: Stack(fit: StackFit.expand, children: [
          hasCover ? Image.file(File(cv), fit: BoxFit.cover) : Container(color: const Color(0xFFF6E2CD), child: const Center(child: Ic('book', s: 32, c: Color(0xFFC4562F)))),
          if (hasVid) const Align(alignment: Alignment.bottomLeft, child: Padding(padding: EdgeInsets.all(6), child: CircleAvatar(radius: 11, backgroundColor: Colors.black54, child: Ic('play', s: 12, c: Colors.white)))),
        ])),
        Expanded(child: Padding(padding: const EdgeInsets.all(12), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('${r['t']}', maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 16)),
          if (d.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 4), child: Text(d, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(color: _dim, fontSize: 13))),
        ]))),
        if (r['fav'] == true) const Padding(padding: EdgeInsets.only(right: 12), child: Ic('star', c: Color(0xFFE0A100))),
      ]),
    ));
  }
}

// ---------- Перегляд рецепта ----------
class Detail extends StatefulWidget {
  final String id;
  const Detail(this.id, {super.key});
  @override
  State<Detail> createState() => _DetailS();
}

class _DetailS extends State<Detail> {
  String get id => widget.id;
  @override
  void initState() { super.initState(); WakelockPlus.enable(); } // екран не гасне, поки готуєте
  @override
  void dispose() { WakelockPlus.disable(); super.dispose(); }

  @override
  Widget build(BuildContext context) => ListenableBuilder(listenable: db, builder: (_, __) {
        final r = db.recipes.where((e) => e['id'] == id).firstOrNull;
        if (r == null) return const Scaffold();
        final vf = '${r['vf'] ?? ''}', cv = '${r['cv'] ?? ''}', link = '${r['v'] ?? ''}';
        final desc = '${r['d'] ?? ''}';
        final lines = desc.split('\n');
        final ck = Set<int>.from((r['ck'] ?? []) as List);
        final folderName = db.folders.where((f) => f['id'] == r['f']).firstOrNull?['n'];

        // таймери зі згаданих у тексті «15 хв», «1 год», «30 сек»
        final timers = <int, String>{};
        for (final m in RegExp(r'(\d+)\s*(год|хв|сек)', caseSensitive: false).allMatches(desc.toLowerCase())) {
          final n = int.parse(m[1]!); final u = m[2]!;
          final s = u == 'год' ? n * 3600 : (u == 'хв' ? n * 60 : n);
          if (s > 0 && s <= 86400) timers[s] = '${m[1]} $u';
        }

        return Scaffold(
          appBar: AppBar(actions: [
            ib('link', () { Clipboard.setData(ClipboardData(text: '${r['t']}\n\n$desc')); ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Скопійовано'))); }, tip: 'Копіювати текст'),
            ib('star', () { r['fav'] = !(r['fav'] == true); db.save(); }, c: r['fav'] == true ? const Color(0xFFE0A100) : null),
            ib('edit', () => Navigator.push(context, MaterialPageRoute(builder: (_) => Edit(r: r)))),
            ib('trash', () async { if (await confirm(context, 'Видалити рецепт?')) { db.removeRecipe(r); if (context.mounted) Navigator.pop(context); } }),
          ]),
          body: ListView(padding: const EdgeInsets.all(16), children: [
            if (vf.isNotEmpty && File(vf).existsSync())
              VideoBox(vf)
            else if (cv.isNotEmpty && File(cv).existsSync())
              ClipRRect(borderRadius: BorderRadius.circular(18), child: Image.file(File(cv), height: 220, width: double.infinity, fit: BoxFit.cover)),
            const SizedBox(height: 14),
            Text('${r['t']}', style: const TextStyle(fontSize: 26, fontWeight: FontWeight.bold)),
            if (folderName != null) Padding(padding: const EdgeInsets.only(top: 4), child: Text('$folderName', style: const TextStyle(color: _dim))),
            if (link.isNotEmpty) Align(alignment: Alignment.centerLeft, child: TextButton.icon(onPressed: () => open(link), icon: const Ic('video', s: 18), label: const Text('Відкрити оригінал'))),
            const SizedBox(height: 6),
            if (timers.isNotEmpty) Padding(padding: const EdgeInsets.only(bottom: 8), child: Wrap(spacing: 8, children: [
              for (final e in timers.entries.take(6)) ActionChip(avatar: const Ic('clock', s: 16), label: Text(e.value), onPressed: () => showDialog(context: context, builder: (_) => TimerDlg(e.key))),
            ])),
            if (desc.trim().isNotEmpty) Row(children: [
              const Expanded(child: Text('Опис', style: TextStyle(fontSize: 19, fontWeight: FontWeight.w700))),
              if (ck.isNotEmpty) TextButton(onPressed: () { r['ck'] = <int>[]; db.save(); }, child: const Text('Скинути')),
              TextButton(onPressed: () { db.fs = (db.fs - 1).clamp(13, 30).toDouble(); db.save(); }, child: const Text('A−')),
              TextButton(onPressed: () { db.fs = (db.fs + 1).clamp(13, 30).toDouble(); db.save(); }, child: const Text('A+')),
            ]),
            for (var i = 0; i < lines.length; i++)
              if (lines[i].trim().isEmpty)
                const SizedBox(height: 10)
              else
                InkWell(
                  borderRadius: BorderRadius.circular(8),
                  onTap: () { if (!ck.remove(i)) ck.add(i); r['ck'] = ck.toList(); db.save(); },
                  onLongPress: () {
                    final t = lines[i].replaceAll(RegExp(r'^[\s•\-*·●▪]+'), '').trim();
                    db.buy.add({'id': db.id(), 't': t, 'd': false}); db.save();
                    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('У список покупок: $t')));
                  },
                  child: Padding(padding: const EdgeInsets.symmetric(vertical: 5, horizontal: 2), child: Text(lines[i], style: TextStyle(
                    fontSize: db.fs, height: 1.4,
                    color: ck.contains(i) ? _dim : null,
                    decoration: ck.contains(i) ? TextDecoration.lineThrough : null)))),
            if (desc.trim().isNotEmpty) const Padding(padding: EdgeInsets.only(top: 14), child: Text('Торкніться рядка — відмітити зробленим. Утримуйте — додати до списку покупок.', style: TextStyle(fontSize: 12, color: _dim))),
            const SizedBox(height: 30),
          ]),
        );
      });
}

// ---------- Створення / редагування (назва, опис, відео) ----------
class Edit extends StatefulWidget {
  final M? r; final String? folder;
  const Edit({super.key, this.r, this.folder});
  @override
  State<Edit> createState() => _EditS();
}

class _EditS extends State<Edit> {
  final t = TextEditingController(), d = TextEditingController(), v = TextEditingController();
  String vf = '';
  String? folder;

  @override
  void initState() {
    super.initState();
    final r = widget.r;
    folder = r?['f'] ?? widget.folder;
    if (r != null) { t.text = '${r['t']}'; d.text = '${r['d'] ?? ''}'; v.text = '${r['v'] ?? ''}'; vf = '${r['vf'] ?? ''}'; }
  }

  void save() {
    if (t.text.trim().isEmpty) { ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Введіть назву'))); return; }
    final M r = widget.r ?? <String, dynamic>{'id': db.id(), 'fav': false, 'cv': ''};
    final nd = d.text.trim();
    if ('${r['d'] ?? ''}' != nd) r['ck'] = <int>[];
    r.addAll({'f': folder, 't': t.text.trim(), 'd': nd, 'v': v.text.trim(), 'vf': vf});
    if (widget.r == null) db.recipes.add(r);
    db.save();
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(widget.r == null ? 'Новий рецепт' : 'Редагування'), actions: [TextButton(onPressed: save, child: const Text('Зберегти'))]),
        body: ListView(padding: const EdgeInsets.all(16), children: [
          TextField(controller: t, decoration: const InputDecoration(labelText: 'Назва')),
          const SizedBox(height: 10),
          DropdownButtonFormField<String?>(
            value: db.folders.any((f) => f['id'] == folder) ? folder : null,
            decoration: const InputDecoration(labelText: 'Папка'),
            items: [const DropdownMenuItem(value: null, child: Text('Без папки')), for (final f in db.folders) DropdownMenuItem(value: f['id'] as String, child: Text(f['n']))],
            onChanged: (x) => folder = x),
          const SizedBox(height: 10),
          TextField(controller: d, minLines: 8, maxLines: 24, decoration: const InputDecoration(labelText: 'Опис', alignLabelWithHint: true)),
          Align(alignment: Alignment.centerLeft, child: TextButton(onPressed: () => setState(() => d.text = clean(d.text)), child: const Text('Прибрати #хештеги'))),
          const SizedBox(height: 6),
          TextField(controller: v, keyboardType: TextInputType.url, decoration: const InputDecoration(labelText: 'Посилання на джерело', prefixIcon: Padding(padding: EdgeInsets.all(12), child: Ic('link', s: 20)))),
          const SizedBox(height: 10),
          Row(children: [
            Expanded(child: OutlinedButton.icon(onPressed: () async {
              final p = await pickVideoFile();
              if (p != null) setState(() => vf = p);
            }, icon: const Ic('video'), label: Text(vf.isEmpty ? 'Додати відео з галереї' : 'Відео додано'))),
            if (vf.isNotEmpty) ib('x', () => setState(() => vf = '')),
          ]),
          const SizedBox(height: 40),
        ]),
      );
}

// ---------- Профіль ----------
class ProfileTab extends StatelessWidget {
  const ProfileTab({super.key});
  @override
  Widget build(BuildContext context) => ListenableBuilder(listenable: db, builder: (_, __) {
        final rs = db.recipes;
        final fav = rs.where((r) => r['fav'] == true).length;
        final withVid = rs.where((r) => '${r['vf'] ?? ''}'.isNotEmpty).length;
        var bytes = 0;
        for (final r in rs) {
          final p = '${r['vf'] ?? ''}';
          if (p.isNotEmpty) { try { bytes += File(p).lengthSync(); } catch (_) {} }
        }
        final size = bytes > (1 << 30) ? '${(bytes / (1 << 30)).toStringAsFixed(1)} ГБ' : '${(bytes / (1 << 20)).round()} МБ';
        Widget tile(String ic, String l, String v) => Card(child: Padding(padding: const EdgeInsets.all(16), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Ic(ic, c: Theme.of(context).colorScheme.primary), const Spacer(),
              Text(v, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold), maxLines: 1, overflow: TextOverflow.ellipsis),
              Text(l, style: const TextStyle(color: _dim)),
            ])));
        return ListView(padding: const EdgeInsets.all(16), children: [
          const SizedBox(height: 8),
          Center(child: CircleAvatar(radius: 40, backgroundColor: const Color(0xFFC4562F), child: const Ic('book', s: 38, c: Colors.white))),
          const SizedBox(height: 12),
          const Center(child: Text('Мій кулінарний профіль', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700))),
          const SizedBox(height: 20),
          GridView.count(shrinkWrap: true, physics: const NeverScrollableScrollPhysics(), crossAxisCount: 2, mainAxisSpacing: 10, crossAxisSpacing: 10, childAspectRatio: 1.4, children: [
            tile('book', 'Рецептів', '${rs.length}'),
            tile('folder', 'Папок', '${db.folders.length}'),
            tile('star', 'Улюблених', '$fav'),
            tile('video', 'З відео', '$withVid'),
            tile('download', 'Відео займають', size),
          ]),
          const SizedBox(height: 10),
          Card(child: Padding(padding: const EdgeInsets.all(12), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Padding(padding: EdgeInsets.only(left: 4, bottom: 8), child: Text('Тема')),
            SizedBox(width: double.infinity, child: SegmentedButton<int>(
              segments: const [ButtonSegment(value: 0, label: Text('Авто')), ButtonSegment(value: 1, label: Text('Світла')), ButtonSegment(value: 2, label: Text('Темна'))],
              selected: {db.tm},
              onSelectionChanged: (x) { db.tm = x.first; db.save(); })),
          ]))),
          if (Platform.isAndroid) Card(child: ListTile(leading: const Ic('refresh'), title: const Text('Оновити yt-dlp'), subtitle: const Text('Якщо TikTok чи YouTube перестали завантажуватись'), onTap: () async {
            try { await _ch.invokeMethod('update'); if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('yt-dlp оновлено'))); }
            catch (e) { if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Помилка: $e'))); }
          })),
          Card(child: ListTile(leading: const Ic('book'), title: const Text('Резервна копія'), subtitle: const Text('Копіює назви, описи й посилання в буфер (самі відео не входять)'), onTap: () { Clipboard.setData(ClipboardData(text: jsonEncode({'f': db.folders, 'r': db.recipes, 'b': db.buy}))); ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Скопійовано'))); })),
          Card(child: ListTile(leading: const Ic('download'), title: const Text('Відновити з копії'), subtitle: const Text('Вставте скопійований текст'), onTap: () async {
            final x = await ask(context, 'Вставте копію');
            if (x == null || x.isEmpty) return;
            try { final m = jsonDecode(x); List<M> c(String k) => List<M>.from((m[k] ?? []).map((e) => M.from(e))); db.folders = c('f'); db.recipes = c('r'); db.buy = c('b'); db.migrate(); db.save(); }
            catch (_) { if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Невірний формат'))); }
          })),
          Card(child: ListTile(leading: const Ic('globe'), title: const Text('Власний сервер yt-dlp (необов’язково)'), subtitle: Text(db.srv.isEmpty ? 'Не використовується' : db.srv), onTap: () async { final x = await ask(context, 'Адреса сервера', init: db.srv); if (x != null) { db.srv = x.replaceAll(RegExp(r'/+$'), ''); db.save(); } })),
        ]);
      });
}

// ---------- Таймер ----------
class TimerDlg extends StatefulWidget {
  final int sec;
  const TimerDlg(this.sec, {super.key});
  @override
  State<TimerDlg> createState() => _TimerS();
}

class _TimerS extends State<TimerDlg> {
  late int left = widget.sec;
  Timer? t;
  @override
  void initState() {
    super.initState();
    t = Timer.periodic(const Duration(seconds: 1), (_) {
      if (left <= 1) { t?.cancel(); HapticFeedback.heavyImpact(); SystemSound.play(SystemSoundType.alert); }
      setState(() => left = left > 0 ? left - 1 : 0);
    });
  }
  @override
  void dispose() { t?.cancel(); super.dispose(); }
  String get txt {
    String p(int x) => x.toString().padLeft(2, '0');
    final h = left ~/ 3600, m = (left % 3600) ~/ 60, s = left % 60;
    return h > 0 ? '$h:${p(m)}:${p(s)}' : '${p(m)}:${p(s)}';
  }
  @override
  Widget build(BuildContext c) => AlertDialog(
        title: Text(left == 0 ? 'Час вийшов' : 'Таймер'),
        content: Text(txt, textAlign: TextAlign.center, style: const TextStyle(fontSize: 48, fontWeight: FontWeight.bold)),
        actions: [FilledButton(onPressed: () => Navigator.pop(c), child: const Text('Закрити'))]);
}

// ---------- Відеоплеєр ----------
class VideoBox extends StatefulWidget {
  final String path;
  const VideoBox(this.path, {super.key});
  @override
  State<VideoBox> createState() => _VideoS();
}

class _VideoS extends State<VideoBox> {
  late final VideoPlayerController c = VideoPlayerController.file(File(widget.path));
  double speed = 1;
  bool loop = true;

  @override
  void initState() {
    super.initState();
    c.initialize().then((_) { if (!mounted) return; c.setLooping(loop); setState(() {}); });
  }
  @override
  void dispose() { c.dispose(); super.dispose(); }

  void toggle() => c.value.isPlaying ? c.pause() : c.play();
  void seek(int s) {
    final p = c.value.position + Duration(seconds: s), d = c.value.duration;
    c.seekTo(p < Duration.zero ? Duration.zero : (p > d ? d : p));
  }
  String fmt(Duration d) => '${d.inMinutes}:${(d.inSeconds % 60).toString().padLeft(2, '0')}';

  Future<void> full() async {
    try {
      await SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
      await SystemChrome.setPreferredOrientations(DeviceOrientation.values);
      if (!mounted) return;
      await Navigator.push(context, MaterialPageRoute(builder: (_) => FullVideo(c)));
    } finally {
      await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
      await SystemChrome.setPreferredOrientations([]);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!c.value.isInitialized) return const SizedBox(height: 200, child: Center(child: CircularProgressIndicator()));
    return ClipRRect(borderRadius: BorderRadius.circular(18), child: Container(color: Colors.black, child: Column(children: [
      GestureDetector(
        onTap: toggle,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.6),
          child: AspectRatio(aspectRatio: c.value.aspectRatio, child: Stack(alignment: Alignment.center, children: [
            VideoPlayer(c),
            ValueListenableBuilder<VideoPlayerValue>(valueListenable: c, builder: (_, v, __) => v.isPlaying ? const SizedBox() : const CircleAvatar(radius: 28, backgroundColor: Colors.black45, child: Ic('play', s: 28, c: Colors.white))),
          ])))),
      VideoProgressIndicator(c, allowScrubbing: true, padding: const EdgeInsets.fromLTRB(12, 8, 12, 2)),
      ValueListenableBuilder<VideoPlayerValue>(valueListenable: c, builder: (_, v, __) => Row(children: [
        const SizedBox(width: 12),
        Expanded(child: Text('${fmt(v.position)} / ${fmt(v.duration)}', style: const TextStyle(color: Colors.white70, fontSize: 12), overflow: TextOverflow.ellipsis)),
        TextButton(style: TextButton.styleFrom(visualDensity: VisualDensity.compact), onPressed: () => seek(-10), child: const Text('−10', style: _white)),
        TextButton(style: TextButton.styleFrom(visualDensity: VisualDensity.compact), onPressed: () => seek(10), child: const Text('+10', style: _white)),
        PopupMenuButton<double>(
          onSelected: (s) { setState(() => speed = s); c.setPlaybackSpeed(s); },
          itemBuilder: (_) => [for (final s in const [0.5, 0.75, 1.0, 1.25, 1.5, 2.0]) PopupMenuItem(value: s, child: Text('${s}x'))],
          child: Padding(padding: const EdgeInsets.symmetric(horizontal: 10), child: Text('${speed}x', style: _white))),
        IconButton(visualDensity: VisualDensity.compact, tooltip: 'Зациклити', onPressed: () { setState(() => loop = !loop); c.setLooping(loop); }, icon: Ic('refresh', s: 20, c: loop ? Colors.orangeAccent : Colors.white54)),
        IconButton(visualDensity: VisualDensity.compact, tooltip: 'На весь екран', onPressed: full, icon: const Ic('full', s: 20, c: Colors.white)),
      ])),
    ])));
  }
}

class FullVideo extends StatelessWidget {
  final VideoPlayerController c;
  const FullVideo(this.c, {super.key});
  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: Colors.black,
        body: Stack(children: [
          Center(child: GestureDetector(
            onTap: () => c.value.isPlaying ? c.pause() : c.play(),
            child: AspectRatio(aspectRatio: c.value.aspectRatio, child: VideoPlayer(c)))),
          Positioned(top: 12, left: 12, child: SafeArea(child: IconButton.filled(style: IconButton.styleFrom(backgroundColor: Colors.black54), onPressed: () => Navigator.pop(context), icon: const Ic('x', c: Colors.white)))),
          Positioned(left: 0, right: 0, bottom: 0, child: SafeArea(child: VideoProgressIndicator(c, allowScrubbing: true, padding: const EdgeInsets.fromLTRB(16, 12, 16, 16)))),
        ]),
      );
}

// ---------- Імпорт відео за посиланням (yt-dlp) ----------
Future<String> _get(String u) async {
  final r = await (await HttpClient().getUrl(Uri.parse(u))).close();
  if (r.statusCode != 200) throw 'HTTP ${r.statusCode}';
  return utf8.decode(await r.expand((e) => e).toList());
}

Future<void> _dl(String u, String p) async {
  final r = await (await HttpClient().getUrl(Uri.parse(u))).close();
  if (r.statusCode != 200) throw 'HTTP ${r.statusCode}';
  await r.pipe(File(p).openWrite());
}

String? autoFolderId(String text) {
  final low = text.toLowerCase();
  for (final c in _cats.entries) {
    if (c.value.any(low.contains)) {
      var f = db.folders.where((x) => x['n'] == c.key).firstOrNull;
      if (f == null) { f = {'id': db.id(), 'n': c.key, 'pin': false}; db.folders.add(f); }
      return f['id'];
    }
  }
  return null;
}

/// Вставили посилання -> завантажили відео -> опис підставився з відео (без хештегів) -> рецепт збережено.
Future<void> importUrl(BuildContext c, String raw) async {
  var url = urlIn(raw) ?? raw.trim();
  if (url.isEmpty) return;
  if (!url.startsWith('http')) url = 'https://$url';
  db.rememberClip(url);

  final dup = db.recipes.where((r) => r['v'] == url).firstOrNull;
  if (dup != null) {
    ScaffoldMessenger.of(c).showSnackBar(const SnackBar(content: Text('Цей рецепт уже є в книзі')));
    Navigator.push(c, MaterialPageRoute(builder: (_) => Detail(dup['id'])));
    return;
  }
  if (!Platform.isAndroid && db.srv.isEmpty) {
    final x = await ask(c, 'Адреса сервера yt-dlp (http://IP:8787)');
    if (x == null || x.isEmpty) return;
    db.srv = x.replaceAll(RegExp(r'/+$'), ''); db.save();
  }
  if (!c.mounted) return;

  final status = ValueNotifier<String>('Читаю опис відео…');
  var dialogOpen = true;
  void close() { if (dialogOpen && c.mounted) { dialogOpen = false; Navigator.pop(c); } }
  showDialog(context: c, barrierDismissible: false, builder: (_) => PopScope(canPop: false, child: AlertDialog(
    content: Row(children: [
      const CircularProgressIndicator(), const SizedBox(width: 20),
      Expanded(child: ValueListenableBuilder<String>(valueListenable: status, builder: (_, v, __) => Text(v))),
    ]))));

  try {
    final dir = (await getApplicationDocumentsDirectory()).path;
    final q = Uri.encodeComponent(url);
    final native = Platform.isAndroid && db.srv.isEmpty;
    final M info = native
        ? M.from(await _ch.invokeMethod('info', {'url': url}))
        : M.from(jsonDecode(await _get('${db.srv}/info?url=$q')));

    // обкладинка = кадр-прев’ю з відео (автоматично)
    var cv = '';
    try {
      if ('${info['thumbnail']}'.startsWith('http')) { final tp = '$dir/${db.id()}.jpg'; await _dl(info['thumbnail'], tp); cv = tp; }
    } catch (_) {}

    // саме відео
    status.value = 'Завантажую відео…';
    var vf = '', failed = false;
    final path = '$dir/${db.id()}.mp4';
    try {
      if (native) { await _ch.invokeMethod('download', {'url': url, 'path': path}); } else { await _dl('${db.srv}/video?url=$q', path); }
      if (!File(path).existsSync() || File(path).lengthSync() == 0) throw 'порожній файл';
      vf = path;
    } catch (_) {
      failed = true;
      try { File(path).deleteSync(); } catch (_) {}
    }

    // опис із відео без хештегів; назва — короткий заголовок
    final rawT = '${info['title'] ?? ''}';
    var d = clean('${info['description'] ?? ''}');
    if (d.isEmpty) d = clean(rawT);
    if (d.length > 4000) d = d.substring(0, 4000);
    final M r = <String, dynamic>{
      'id': db.id(), 'fav': false, 'f': autoFolderId('$rawT $d'),
      't': shortTitle(rawT, d), 'd': d, 'v': url, 'vf': vf, 'cv': cv, 'ck': <int>[],
    };
    db.recipes.add(r);
    db.save();
    close();
    if (!c.mounted) return;
    if (failed) ScaffoldMessenger.of(c).showSnackBar(const SnackBar(content: Text('Відео не вдалося завантажити — рецепт збережено з посиланням')));
    Navigator.push(c, MaterialPageRoute(builder: (_) => Detail(r['id'])));
  } catch (e) {
    close();
    if (c.mounted) ScaffoldMessenger.of(c).showSnackBar(SnackBar(content: Text('Не вдалося імпортувати: $e')));
  }
}

// ---------- Браузер ----------
class BrowserTab extends StatefulWidget {
  const BrowserTab({super.key});
  @override
  State<BrowserTab> createState() => _BrowserS();
}

class _BrowserS extends State<BrowserTab> {
  final u = TextEditingController();
  String cur = '';
  late final WebViewController w = WebViewController()
    ..setJavaScriptMode(JavaScriptMode.unrestricted)
    ..setNavigationDelegate(NavigationDelegate(onPageStarted: (x) { cur = x; u.text = x; }))
    ..loadRequest(Uri.parse('https://www.google.com/search?q=рецепти'));

  void go(String s) {
    s = s.trim();
    if (s.isEmpty) return;
    final isUrl = s.contains('.') && !s.contains(' ');
    w.loadRequest(Uri.parse(isUrl ? (s.startsWith('http') ? s : 'https://$s') : 'https://www.google.com/search?q=${Uri.encodeComponent(s)}'));
  }

  @override
  Widget build(BuildContext context) => Column(children: [
        Padding(padding: const EdgeInsets.fromLTRB(4, 6, 4, 6), child: Row(children: [
          ib('back', () => w.goBack()), ib('forward', () => w.goForward()),
          Expanded(child: TextField(controller: u, onSubmitted: go, textInputAction: TextInputAction.go, decoration: const InputDecoration(hintText: 'Пошук або адреса', isDense: true))),
          ib('refresh', () => w.reload()),
          ib('download', () { if (cur.isNotEmpty) importUrl(context, cur); }, tip: 'Додати відео зі сторінки'),
        ])),
        Expanded(child: WebViewWidget(controller: w)),
      ]);
}

// ---------- Покупки ----------
class ShoppingList extends StatelessWidget {
  const ShoppingList({super.key});
  @override
  Widget build(BuildContext context) => ListenableBuilder(listenable: db, builder: (_, __) => Scaffold(
        backgroundColor: Colors.transparent,
        appBar: AppBar(title: const Text('Покупки'), automaticallyImplyLeading: false),
        floatingActionButton: FloatingActionButton(onPressed: () async {
          final n = await ask(context, 'Що купити?');
          if (n != null && n.isNotEmpty) { db.buy.add({'id': db.id(), 't': n, 'd': false}); db.save(); }
        }, child: const Ic('plus', c: Colors.white)),
        body: db.buy.isEmpty
            ? const Center(child: Text('Список порожній', style: TextStyle(color: _dim)))
            : ListView(padding: const EdgeInsets.fromLTRB(8, 8, 8, 90), children: [
                for (final b in db.buy) CheckboxListTile(
                  value: b['d'] == true, controlAffinity: ListTileControlAffinity.leading,
                  title: Text(b['t'], style: TextStyle(decoration: b['d'] == true ? TextDecoration.lineThrough : null)),
                  secondary: ib('x', () { db.buy.remove(b); db.save(); }),
                  onChanged: (v) { b['d'] = v; db.save(); }),
                TextButton(onPressed: () { db.buy.removeWhere((b) => b['d'] == true); db.save(); }, child: const Text('Прибрати куплене')),
              ])));
}

// ---------- Автопапки ----------
const _cats = {
  'Перші страви': ['суп', 'борщ', 'бульйон', 'розсольник', 'харчо', 'юшка'],
  'Десерти': ['торт', 'печиво', 'пиріг', 'кекс', 'млинц', 'десерт', 'тістечк', 'морозив', 'сирник', 'вафл'],
  'Салати': ['салат', 'вінегрет'],
  'Випічка': ['хліб', 'булоч', 'пиріжк', 'піца', 'лаваш', 'тісто'],
  'М’ясні страви': ['м’яс', 'курк', 'свинин', 'яловичин', 'котлет', 'відбивн', 'шашлик', 'печеня', 'фарш'],
  'Рибні страви': ['риб', 'лосос', 'оселедець', 'тунець', 'креветк'],
  'Напої': ['компот', 'смузі', 'коктейль', 'лимонад', 'морс'],
  'Сніданки': ['омлет', 'каша', 'гранола', 'яєчня', 'тост'],
};

// ---------- Міри ----------
const _prods = {
  'Вода / молоко': [250, 15, 5], 'Борошно': [160, 10, 3], 'Цукор': [200, 25, 8], 'Сіль': [300, 30, 10], 'Олія': [230, 17, 5],
  'Вершкове масло': [240, 20, 5], 'Крупа (рис, гречка)': [210, 20, 7], 'Какао': [120, 15, 5], 'Мед': [320, 30, 10],
};

class MeasureDlg extends StatefulWidget {
  const MeasureDlg({super.key});
  @override
  State<MeasureDlg> createState() => _MeasS();
}

class _MeasS extends State<MeasureDlg> {
  String p = _prods.keys.first;
  int u = 0;
  final a = TextEditingController(text: '1');
  @override
  Widget build(BuildContext c) {
    final n = double.tryParse(a.text.replaceAll(',', '.')) ?? 0;
    return AlertDialog(
      title: const Text('Міри у грами'),
      content: Column(mainAxisSize: MainAxisSize.min, children: [
        DropdownButtonFormField<String>(value: p, items: [for (final k in _prods.keys) DropdownMenuItem(value: k, child: Text(k))], onChanged: (x) => setState(() => p = x!)),
        const SizedBox(height: 10),
        Row(children: [
          Expanded(child: TextField(controller: a, keyboardType: TextInputType.number, onChanged: (_) => setState(() {}))),
          const SizedBox(width: 10),
          DropdownButton<int>(value: u, items: const [DropdownMenuItem(value: 0, child: Text('склянка')), DropdownMenuItem(value: 1, child: Text('ст.л.')), DropdownMenuItem(value: 2, child: Text('ч.л.'))], onChanged: (x) => setState(() => u = x!)),
        ]),
        const SizedBox(height: 14),
        Text('≈ ${(n * _prods[p]![u]).round()} г', style: const TextStyle(fontSize: 26, fontWeight: FontWeight.bold)),
      ]),
      actions: [TextButton(onPressed: () => Navigator.pop(c), child: const Text('Закрити'))]);
  }
}

// ---------- Що приготувати з наявного (пошук за словами в описі) ----------
class Fridge extends StatelessWidget {
  final List<String> have;
  const Fridge(this.have, {super.key});
  @override
  Widget build(BuildContext context) {
    final rs = db.recipes.map((r) {
      final text = '${r['t']} ${r['d']}'.toLowerCase();
      return (r, have.where(text.contains).length);
    }).where((x) => x.$2 > 0).toList()..sort((a, b) => b.$2.compareTo(a.$2));
    return Scaffold(
      appBar: AppBar(title: const Text('З того, що є')),
      body: rs.isEmpty
          ? const Center(child: Text('Нічого не знайдено', style: TextStyle(color: _dim)))
          : ListView(padding: const EdgeInsets.all(16), children: [
              for (final x in rs) Card(margin: const EdgeInsets.only(bottom: 10), child: ListTile(
                title: Text('${x.$1['t']}'), subtitle: Text('Збігів: ${x.$2} з ${have.length}'),
                onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => Detail(x.$1['id']))))),
            ]),
    );
  }
}
