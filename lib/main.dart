import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:pdfx/pdfx.dart';

import 'api.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Api.instance.init();
  runApp(const JobBoardApp());
}

class JobBoardApp extends StatelessWidget {
  const JobBoardApp({super.key});

  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'JobBoard',
        debugShowCheckedModeBanner: false,
        theme: ThemeData(colorScheme: ColorScheme.fromSeed(seedColor: Colors.indigo), useMaterial3: true),
        home: const HomeShell(),
      );
}

// ---------- utilità ----------

void snack(BuildContext c, String msg) =>
    ScaffoldMessenger.of(c).showSnackBar(SnackBar(content: Text(msg)));

String fmtDate(String? iso) {
  final d = DateTime.tryParse(iso ?? '');
  if (d == null) return '';
  String p(int n) => n.toString().padLeft(2, '0');
  return '${p(d.day)}/${p(d.month)}/${d.year} ${p(d.hour)}:${p(d.minute)}';
}

/// Lista caricata dal server con pull-to-refresh, stato di errore e stato vuoto.
class AsyncList extends StatefulWidget {
  final Future<List<Map<String, dynamic>>> Function() load;
  final Widget Function(BuildContext, Map<String, dynamic>) itemBuilder;
  final String emptyText;
  const AsyncList({super.key, required this.load, required this.itemBuilder, required this.emptyText});

  @override
  State<AsyncList> createState() => AsyncListState();
}

class AsyncListState extends State<AsyncList> {
  late Future<List<Map<String, dynamic>>> _future = widget.load();

  void reload() => setState(() => _future = widget.load());

  @override
  Widget build(BuildContext context) => FutureBuilder(
        future: _future,
        builder: (context, snap) {
          if (snap.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snap.hasError) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  Text('${snap.error}', textAlign: TextAlign.center),
                  const SizedBox(height: 12),
                  FilledButton(onPressed: reload, child: const Text('Riprova')),
                ]),
              ),
            );
          }
          final items = snap.data!;
          return RefreshIndicator(
            onRefresh: () async {
              reload();
              await _future.catchError((_) => <Map<String, dynamic>>[]);
            },
            child: items.isEmpty
                ? ListView(children: [
                    Padding(padding: const EdgeInsets.all(48), child: Center(child: Text(widget.emptyText)))
                  ])
                : ListView.builder(
                    itemCount: items.length,
                    itemBuilder: (c, i) => widget.itemBuilder(c, items[i]),
                  ),
          );
        },
      );
}

// ---------- area pubblica (candidato) ----------

/// Struttura principale: "Annunci" (candidato, senza login) e "Azienda" (login / area riservata).
class HomeShell extends StatefulWidget {
  const HomeShell({super.key});
  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int _tab = 0;
  bool _wasLoggedIn = Api.instance.loggedIn;

  @override
  void initState() {
    super.initState();
    Api.instance.addListener(_onApi);
  }

  @override
  void dispose() {
    Api.instance.removeListener(_onApi);
    super.dispose();
  }

  void _onApi() {
    final now = Api.instance.loggedIn;
    // logout (o sessione scaduta): si torna alla schermata pubblica
    if (_wasLoggedIn && !now && _tab != 0) setState(() => _tab = 0);
    _wasLoggedIn = now;
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        body: IndexedStack(index: _tab, children: const [BoardScreen(), CompanyTab()]),
        bottomNavigationBar: NavigationBar(
          selectedIndex: _tab,
          onDestinationSelected: (i) {
            setState(() => _tab = i);
            Api.instance.bump(); // ricarica gli elenchi
          },
          destinations: const [
            NavigationDestination(icon: Icon(Icons.work_outline), selectedIcon: Icon(Icons.work), label: 'Annunci'),
            NavigationDestination(icon: Icon(Icons.business_outlined), selectedIcon: Icon(Icons.business), label: 'Azienda'),
          ],
        ),
      );
}

class CompanyTab extends StatelessWidget {
  const CompanyTab({super.key});
  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Api.instance,
        builder: (_, _) => Api.instance.loggedIn ? const DashboardScreen() : const LoginScreen(),
      );
}

class BoardScreen extends StatelessWidget {
  const BoardScreen({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(
          title: const Text('Bacheca annunci'),
          actions: [
            IconButton(
              tooltip: 'Impostazioni server',
              icon: const Icon(Icons.settings),
              onPressed: () =>
                  Navigator.push(context, MaterialPageRoute(builder: (_) => const SettingsScreen())),
            ),
          ],
        ),
        body: ListenableBuilder(
          listenable: Api.instance,
          builder: (_, _) => AsyncList(
            key: ValueKey('board-${Api.instance.revision}'),
            load: Api.instance.jobs,
            emptyText: 'Nessun annuncio pubblicato',
            itemBuilder: (c, j) => Card(
              margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              child: ListTile(
                title: Text(j['title'], style: const TextStyle(fontWeight: FontWeight.bold)),
                subtitle: Text('${j['companyName']}${(j['location'] ?? '') == '' ? '' : ' · ${j['location']}'}'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => Navigator.push(c, MaterialPageRoute(builder: (_) => JobDetailScreen(job: j))),
              ),
            ),
          ),
        ),
      );
}

class JobDetailScreen extends StatelessWidget {
  final Map<String, dynamic> job;
  const JobDetailScreen({super.key, required this.job});

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Dettaglio annuncio')),
        body: ListView(padding: const EdgeInsets.all(16), children: [
          Text(job['title'], style: Theme.of(context).textTheme.headlineSmall),
          const SizedBox(height: 4),
          Text(job['companyName'], style: Theme.of(context).textTheme.titleMedium),
          if ((job['location'] ?? '') != '') Text(job['location']),
          Text('Pubblicato il ${fmtDate(job['createdAt'])}', style: Theme.of(context).textTheme.bodySmall),
          const Divider(height: 32),
          Text(job['description']),
        ]),
        bottomNavigationBar: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: FilledButton.icon(
              icon: const Icon(Icons.send),
              label: const Text('Candidati'),
              onPressed: () =>
                  Navigator.push(context, MaterialPageRoute(builder: (_) => ApplyScreen(job: job))),
            ),
          ),
        ),
      );
}

class ApplyScreen extends StatefulWidget {
  final Map<String, dynamic> job;
  const ApplyScreen({super.key, required this.job});
  @override
  State<ApplyScreen> createState() => _ApplyScreenState();
}

class _ApplyScreenState extends State<ApplyScreen> {
  final _form = GlobalKey<FormState>();
  final _first = TextEditingController();
  final _last = TextEditingController();
  final _email = TextEditingController();
  final _phone = TextEditingController();
  final _message = TextEditingController();
  PlatformFile? _cv;
  bool _sending = false;

  Future<void> _pick() async {
    final r = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['pdf'],
    );
    if (r != null && r.files.single.path != null) setState(() => _cv = r.files.single);
  }

  Future<void> _submit() async {
    if (!_form.currentState!.validate()) return;
    if (_cv == null) {
      snack(context, 'Allega il curriculum');
      return;
    }
    setState(() => _sending = true);
    try {
      await Api.instance.apply(
        widget.job['id'],
        {
          'firstName': _first.text.trim(),
          'lastName': _last.text.trim(),
          'email': _email.text.trim(),
          'phone': _phone.text.trim(),
          'message': _message.text.trim(),
        },
        _cv!.path!,
        _cv!.name,
      );
      if (!mounted) return;
      await showDialog(
        context: context,
        barrierDismissible: false,
        builder: (c) => AlertDialog(
          icon: const Icon(Icons.check_circle, color: Colors.green, size: 48),
          title: const Text('Candidatura inviata'),
          content: Text('La tua candidatura per "${widget.job['title']}" è stata registrata.'),
          actions: [TextButton(onPressed: () => Navigator.pop(c), child: const Text('OK'))],
        ),
      );
      if (mounted) Navigator.popUntil(context, (r) => r.isFirst);
    } on ApiException catch (e) {
      if (mounted) snack(context, e.message);
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  String? _required(String? v) => (v == null || v.trim().isEmpty) ? 'Campo obbligatorio' : null;

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Candidatura')),
        body: Form(
          key: _form,
          child: ListView(padding: const EdgeInsets.all(16), children: [
            Text(widget.job['title'], style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 16),
            TextFormField(
                controller: _first,
                decoration: const InputDecoration(labelText: 'Nome', border: OutlineInputBorder()),
                validator: _required),
            const SizedBox(height: 12),
            TextFormField(
                controller: _last,
                decoration: const InputDecoration(labelText: 'Cognome', border: OutlineInputBorder()),
                validator: _required),
            const SizedBox(height: 12),
            TextFormField(
              controller: _email,
              keyboardType: TextInputType.emailAddress,
              decoration: const InputDecoration(labelText: 'Email', border: OutlineInputBorder()),
              validator: (v) => RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch((v ?? '').trim()) ? null : 'Email non valida',
            ),
            const SizedBox(height: 12),
            TextFormField(
                controller: _phone,
                keyboardType: TextInputType.phone,
                decoration: const InputDecoration(labelText: 'Telefono (facoltativo)', border: OutlineInputBorder())),
            const SizedBox(height: 12),
            TextFormField(
                controller: _message,
                maxLines: 3,
                decoration: const InputDecoration(labelText: 'Messaggio (facoltativo)', border: OutlineInputBorder())),
            const SizedBox(height: 16),
            OutlinedButton.icon(
              onPressed: _pick,
              icon: const Icon(Icons.attach_file),
              label: Text(_cv == null ? 'Allega curriculum (PDF)' : _cv!.name),
            ),
            const SizedBox(height: 24),
            FilledButton(
              onPressed: _sending ? null : _submit,
              child: _sending
                  ? const SizedBox(height: 20, width: 20, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Text('Invia candidatura'),
            ),
          ]),
        ),
      );
}

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});
  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  final _url = TextEditingController(text: Api.instance.baseUrl);

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Impostazioni server')),
        body: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(children: [
            TextField(
              controller: _url,
              keyboardType: TextInputType.url,
              decoration: const InputDecoration(
                labelText: 'Indirizzo del server',
                helperText: 'Emulatore: http://10.0.2.2:8080 · Smartphone: http://<IP-del-PC>:8080',
                helperMaxLines: 2,
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 16),
            FilledButton(
              onPressed: () async {
                await Api.instance.setBaseUrl(_url.text);
                if (context.mounted) Navigator.pop(context);
              },
              child: const Text('Salva'),
            ),
          ]),
        ),
      );
}

// ---------- area riservata (azienda) ----------

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});
  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _email = TextEditingController();
  final _password = TextEditingController();
  bool _busy = false;

  Future<void> _login() async {
    setState(() => _busy = true);
    try {
      await Api.instance.login(_email.text.trim(), _password.text);
    } on ApiException catch (e) {
      if (mounted) snack(context, e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(
          title: const Text('Accesso aziende'),
          actions: [
            IconButton(
              tooltip: 'Impostazioni server',
              icon: const Icon(Icons.settings),
              onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const SettingsScreen())),
            ),
          ],
        ),
        body: ListView(padding: const EdgeInsets.all(16), children: [
          TextField(
              controller: _email,
              keyboardType: TextInputType.emailAddress,
              decoration: const InputDecoration(labelText: 'Email', border: OutlineInputBorder())),
          const SizedBox(height: 12),
          TextField(
              controller: _password,
              obscureText: true,
              decoration: const InputDecoration(labelText: 'Password', border: OutlineInputBorder())),
          const SizedBox(height: 16),
          FilledButton(
            onPressed: _busy ? null : _login,
            child: _busy
                ? const SizedBox(height: 20, width: 20, child: CircularProgressIndicator(strokeWidth: 2))
                : const Text('Accedi'),
          ),
          TextButton(
            onPressed: () async {
              final ok = await Navigator.push<bool>(
                  context, MaterialPageRoute(builder: (_) => const RegisterScreen()));
              if (ok == true && context.mounted) snack(context, 'Account creato: ora puoi accedere');
            },
            child: const Text('Non hai un account? Registrati'),
          ),
        ]),
      );
}

class RegisterScreen extends StatefulWidget {
  const RegisterScreen({super.key});
  @override
  State<RegisterScreen> createState() => _RegisterScreenState();
}

class _RegisterScreenState extends State<RegisterScreen> {
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _email = TextEditingController();
  final _password = TextEditingController();
  bool _busy = false;

  Future<void> _register() async {
    if (!_form.currentState!.validate()) return;
    setState(() => _busy = true);
    try {
      await Api.instance.register(_name.text.trim(), _email.text.trim(), _password.text);
      if (mounted) Navigator.pop(context, true);
    } on ApiException catch (e) {
      if (mounted) snack(context, e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Registrazione azienda')),
        body: Form(
          key: _form,
          child: ListView(padding: const EdgeInsets.all(16), children: [
            TextFormField(
              controller: _name,
              decoration: const InputDecoration(labelText: 'Nome azienda', border: OutlineInputBorder()),
              validator: (v) => (v ?? '').trim().isEmpty ? 'Campo obbligatorio' : null,
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _email,
              keyboardType: TextInputType.emailAddress,
              decoration: const InputDecoration(labelText: 'Email', border: OutlineInputBorder()),
              validator: (v) => RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch((v ?? '').trim()) ? null : 'Email non valida',
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _password,
              obscureText: true,
              decoration: const InputDecoration(labelText: 'Password (min. 6 caratteri)', border: OutlineInputBorder()),
              validator: (v) => (v ?? '').length < 6 ? 'Almeno 6 caratteri' : null,
            ),
            const SizedBox(height: 16),
            FilledButton(
              onPressed: _busy ? null : _register,
              child: _busy
                  ? const SizedBox(height: 20, width: 20, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Text('Registrati'),
            ),
          ]),
        ),
      );
}

class DashboardScreen extends StatefulWidget {
  const DashboardScreen({super.key});
  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen> {
  Future<void> _logout() async {
    await Api.instance.logout(); // la shell torna alla sezione "Annunci"
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(
          title: Text(Api.instance.companyName ?? 'Area riservata'),
          actions: [
            IconButton(tooltip: 'Logout', icon: const Icon(Icons.logout), onPressed: _logout),
          ],
        ),
        body: ListenableBuilder(
          listenable: Api.instance,
          builder: (_, _) => AsyncList(
            key: ValueKey('my-${Api.instance.revision}'),
            load: Api.instance.myJobs,
            emptyText: 'Non hai ancora pubblicato annunci',
            itemBuilder: (c, j) {
              final n = j['applicationsCount'] ?? 0;
              return Card(
                margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                child: ListTile(
                  title: Text(j['title'], style: const TextStyle(fontWeight: FontWeight.bold)),
                  subtitle: Text('${fmtDate(j['createdAt'])} · $n candidatur${n == 1 ? 'a' : 'e'}'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => Navigator.push(c, MaterialPageRoute(builder: (_) => ApplicationsScreen(job: j))),
                ),
              );
            },
          ),
        ),
        floatingActionButton: FloatingActionButton.extended(
          icon: const Icon(Icons.add),
          label: const Text('Nuovo annuncio'),
          onPressed: () async {
            final created = await Navigator.push<bool>(
                context, MaterialPageRoute(builder: (_) => const CreateJobScreen()));
            if (created == true && context.mounted) snack(context, 'Annuncio pubblicato');
          },
        ),
      );
}

class CreateJobScreen extends StatefulWidget {
  const CreateJobScreen({super.key});
  @override
  State<CreateJobScreen> createState() => _CreateJobScreenState();
}

class _CreateJobScreenState extends State<CreateJobScreen> {
  final _form = GlobalKey<FormState>();
  final _title = TextEditingController();
  final _description = TextEditingController();
  final _location = TextEditingController();
  bool _busy = false;

  Future<void> _publish() async {
    if (!_form.currentState!.validate()) return;
    setState(() => _busy = true);
    try {
      await Api.instance.createJob(_title.text.trim(), _description.text.trim(), _location.text.trim());
      if (mounted) Navigator.pop(context, true);
    } on ApiException catch (e) {
      if (mounted) snack(context, e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String? _required(String? v) => (v == null || v.trim().isEmpty) ? 'Campo obbligatorio' : null;

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Nuovo annuncio')),
        body: Form(
          key: _form,
          child: ListView(padding: const EdgeInsets.all(16), children: [
            TextFormField(
                controller: _title,
                decoration: const InputDecoration(labelText: 'Titolo', border: OutlineInputBorder()),
                validator: _required),
            const SizedBox(height: 12),
            TextFormField(
                controller: _location,
                decoration: const InputDecoration(labelText: 'Sede (facoltativa)', border: OutlineInputBorder())),
            const SizedBox(height: 12),
            TextFormField(
                controller: _description,
                maxLines: 8,
                decoration: const InputDecoration(
                    labelText: 'Descrizione', alignLabelWithHint: true, border: OutlineInputBorder()),
                validator: _required),
            const SizedBox(height: 16),
            FilledButton(
              onPressed: _busy ? null : _publish,
              child: _busy
                  ? const SizedBox(height: 20, width: 20, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Text('Pubblica'),
            ),
          ]),
        ),
      );
}

class ApplicationsScreen extends StatelessWidget {
  final Map<String, dynamic> job;
  const ApplicationsScreen({super.key, required this.job});

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(job['title'])),
        body: AsyncList(
          load: () => Api.instance.applications(job['id']),
          emptyText: 'Nessuna candidatura ricevuta',
          itemBuilder: (c, a) => Card(
            margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            child: ListTile(
              leading: const CircleAvatar(child: Icon(Icons.person)),
              title: Text('${a['firstName']} ${a['lastName']}'),
              subtitle: Text('${a['email']}\n${fmtDate(a['createdAt'])}'),
              isThreeLine: true,
              trailing: const Icon(Icons.chevron_right),
              onTap: () => Navigator.push(c, MaterialPageRoute(builder: (_) => ApplicationDetailScreen(app: a))),
            ),
          ),
        ),
      );
}

class CvViewerScreen extends StatefulWidget {
  final String name;
  final Uint8List bytes;
  const CvViewerScreen({super.key, required this.name, required this.bytes});
  @override
  State<CvViewerScreen> createState() => _CvViewerScreenState();
}

class _CvViewerScreenState extends State<CvViewerScreen> {
  late final PdfControllerPinch _controller =
      PdfControllerPinch(document: PdfDocument.openData(widget.bytes));

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(widget.name)),
        body: PdfViewPinch(
          controller: _controller,
          onDocumentError: (e) => snack(context, 'Impossibile aprire il PDF'),
        ),
      );
}

class ApplicationDetailScreen extends StatelessWidget {
  final Map<String, dynamic> app;
  const ApplicationDetailScreen({super.key, required this.app});

  Widget _row(String label, String? value) => (value == null || value.isEmpty)
      ? const SizedBox.shrink()
      : ListTile(title: Text(label, style: const TextStyle(fontSize: 12)), subtitle: Text(value, style: const TextStyle(fontSize: 16)));

  Future<void> _openCv(BuildContext context) async {
    try {
      final bytes = await Api.instance.downloadCv(app['id']);
      if (!context.mounted) return;
      Navigator.push(context, MaterialPageRoute(builder: (_) => CvViewerScreen(name: app['cvName'], bytes: bytes)));
    } on ApiException catch (e) {
      if (context.mounted) snack(context, e.message);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Candidato')),
        body: ListView(children: [
          _row('Nome', app['firstName']),
          _row('Cognome', app['lastName']),
          _row('Email', app['email']),
          _row('Telefono', app['phone']),
          _row('Messaggio', app['message']),
          _row('Inviata il', fmtDate(app['createdAt'])),
          Padding(
            padding: const EdgeInsets.all(16),
            child: FilledButton.icon(
              icon: const Icon(Icons.description),
              label: Text('Apri curriculum (${app['cvName']})'),
              onPressed: () => _openCv(context),
            ),
          ),
        ]),
      );
}
