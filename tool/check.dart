// The same checks here and on GitHub:  dart run tool/check.dart [part ...]
// Parts: format analyze guard test database server browser web apk.
// No part means format, analyze, guard, test and web. `database` needs Docker,
// `server` a local Supabase, `browser` needs Chrome and its chromedriver.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

const parts = {
  'format': [
    'dart',
    'format',
    '--output=none',
    '--set-exit-if-changed',
    'lib',
    'test',
    'tool',
    'integration_test',
    'test_driver',
    'film',
  ],
  'analyze': ['flutter', 'analyze', '--fatal-infos'],
  'test': ['flutter', 'test', '--exclude-tags=database'],
  'web': ['flutter', 'build', 'web', '--release', '--no-web-resources-cdn'],
  'apk': ['flutter', 'build', 'apk', '--release'],
};

const folders = ['integration_test', 'test_driver', 'film'];

Future<void> main(List<String> args) async {
  final wanted = args.isEmpty ? ['format', 'analyze', 'guard', 'test', 'web'] : args;
  final failed = <String>[];
  for (final part in wanted) {
    stdout.writeln('\n== $part');
    final int code;
    if (part == 'guard') {
      final found = await guard();
      found.forEach(stdout.writeln);
      code = found.length;
    } else if (part == 'database') {
      code = await database();
    } else if (part == 'browser') {
      code = await browser();
    } else if (part == 'server') {
      code = await server();
    } else {
      final command = parts[part];
      if (command == null) {
        stderr.writeln('Unknown part "$part"');
        exit(64);
      }
      // Folders that a later part of the work adds are left out until they are there.
      code = await run([
        for (final c in command)
          if (part != 'format' || !folders.contains(c) || Directory(c).existsSync()) c,
      ]);
    }
    if (code != 0) failed.add(part);
  }
  if (failed.isNotEmpty) {
    stderr.writeln('\nFailed: ${failed.join(', ')}');
    exit(1);
  }
  stdout.writeln('\nAll good: ${wanted.join(', ')}');
}

Future<int> run(List<String> command, {Map<String, String>? environment}) async {
  final p = await Process.start(
    command.first,
    command.skip(1).toList(),
    runInShell: true,
    environment: environment,
    mode: ProcessStartMode.inheritStdio,
  );
  return p.exitCode;
}

/// The whole app in a real Chrome.
Future<int> browser() async {
  final dir = Platform.environment['CHROMEWEBDRIVER'];
  final Process driver;
  try {
    driver = await Process.start(dir == null ? 'chromedriver' : '$dir/chromedriver', ['--port=4444']);
  } on ProcessException {
    stderr.writeln('chromedriver is needed for this part');
    return 1;
  }
  unawaited(driver.stdout.drain<void>());
  unawaited(driver.stderr.drain<void>());
  try {
    return await run([
      'flutter',
      'drive',
      '--driver=test_driver/integration_test.dart',
      '--target=integration_test/main_path_test.dart', //
      '--device-id=web-server', '--browser-name=chrome', '--headless', '--release', '--no-web-resources-cdn',
    ]);
  } finally {
    driver.kill();
  }
}

/// The app's own client against a whole Supabase that runs here: `npx supabase start` comes first.
Future<int> server() async {
  final p = await Process.run('npx', ['supabase', 'status', '-o', 'json'], runInShell: true);
  final said = '${p.stdout}', from = said.indexOf('{');
  if (p.exitCode != 0 || from < 0) {
    stderr.writeln('Start it first: npx supabase start');
    return 1;
  }
  final m = jsonDecode(said.substring(from, said.lastIndexOf('}') + 1)) as Map<String, Object?>;
  return run(
    ['flutter', 'test', '--tags=database', 'test/server'],
    environment: {
      'TEST_SUPABASE_URL': '${m['API_URL']}',
      'TEST_SUPABASE_KEY': '${m['PUBLISHABLE_KEY'] ?? m['ANON_KEY']}', //
    },
  );
}

/// All migrations from zero on an empty Postgres, then the rules against it.
Future<int> database() async {
  const name = 'halfstub_check_db', port = '55455';
  Future<ProcessResult> docker(List<String> args) => Process.run('docker', args);
  await docker(['rm', '-f', name]);
  final up = await docker(
    [
      'run',
      '-d',
      '--name',
      name,
      '-e',
      'POSTGRES_PASSWORD=test',
      '-p',
      '127.0.0.1:$port:5432',
      'postgres:17-alpine@sha256:84962f84a57fd2e6333de040999ad81cb6497e10bbf428579955fec06c5db325',
    ], //
  );
  if (up.exitCode != 0) {
    stderr.writeln('Docker is needed for this part. ${up.stderr}');
    return 1;
  }
  try {
    // The image starts once for itself, without a network, before it is really up.
    var ready = false;
    for (var i = 0; i < 60 && !ready; i++) {
      ready = (await docker(['exec', name, 'pg_isready', '-q', '-h', '127.0.0.1'])).exitCode == 0;
      if (!ready) await Future<void>.delayed(const Duration(seconds: 1));
    }
    if (!ready) {
      stderr.writeln('The database did not start');
      return 1;
    }
    final migrations = [
      for (final f in Directory('supabase/migrations').listSync().whereType<File>())
        if (f.path.endsWith('.sql')) f,
    ]..sort((a, b) => a.path.compareTo(b.path));
    for (final file in [File('supabase/tests/supabase_stub.sql'), ...migrations]) {
      final p = await Process.start('docker', [
        'exec',
        '-i',
        name,
        'psql',
        '-U',
        'postgres',
        '-v',
        'ON_ERROR_STOP=1',
        '-q',
      ]);
      final said = p.stderr.transform(utf8.decoder).join();
      unawaited(p.stdout.drain<void>());
      p.stdin.add(file.readAsBytesSync());
      await p.stdin.close();
      if (await p.exitCode != 0) {
        stderr.writeln('${file.path}: ${await said}');
        return 1;
      }
    }
    return await run(['flutter', 'test', '--tags=database', 'test/database'], environment: {'TEST_DB_PORT': port});
  } finally {
    await docker(['rm', '-f', name]);
  }
}

/// Files in git that must not be public. Values are never printed.
Future<List<String>> guard([String folder = '.']) async {
  Future<Set<String>?> git(List<String> args) async {
    final p = await Process.run('git', ['ls-files', '-z', ...args], workingDirectory: folder, stdoutEncoding: utf8);
    return p.exitCode == 0 ? {...(p.stdout as String).split('\u0000').where((n) => n.isNotEmpty)} : null;
  }

  final names = await git(['--cached', '--others', '--exclude-standard']), gone = await git(['--deleted']);
  if (names == null || gone == null) return ['git could not list the files, so nothing was checked'];
  names.removeAll(gone);
  if (names.isEmpty) return ['there are no files, so nothing was checked'];
  final out = <String>[];
  for (final name in names) {
    if (forbiddenName(name)) out.add('$name: this file must not be in the repo');
    final file = File('$folder/$name');
    if (!file.existsSync()) {
      out.add('$name: could not be opened, so it was not checked');
      continue;
    }
    for (final what in problemsIn(textOf(file.readAsBytesSync()))) {
      out.add('$name: $what');
    }
  }
  return out;
}

/// Without its zero bytes, UTF-16 is readable too, and so is the text inside pictures and fonts.
String textOf(List<int> bytes) => String.fromCharCodes(bytes.where((b) => b != 0));

bool forbiddenName(String name) =>
    RegExp(r'(^|/)\.env(?!\.example$)|\.env$|\.(jks|keystore|pem|p12)$|(^|/)key\.properties$').hasMatch(name);

final _secret = RegExp(
  r'AKIA[0-9A-Z]{16}|gh[pousr]_[A-Za-z0-9]{20,}|github_pat_\w{20,}|\bsk[-_](live|test|proj|ant)[A-Za-z0-9_-]{10,}|'
  r'sb_secret_\w{8,}|postgres(ql)?://[^\s:/]+:[^\s@]+@(?!127\.0\.0\.1|localhost)|'
  r'AIza[A-Za-z0-9_-]{20,}|eyJ[A-Za-z0-9_-]{10,}\.[A-Za-z0-9_-]{10,}|BEGIN [A-Z ]*PRIVATE KEY',
);
final _path = RegExp(r'(?<!\\)\b[a-zA-Z]:[\\/]+[\w. -]+[\\/]+[\w.-]|/(home|users)/[\w.-]+/', caseSensitive: false);
final _mail = RegExp(r'\b[\w.+-]+@(gmail|outlook|hotmail|yahoo|icloud|proton)\.\w+', caseSensitive: false);

List<String> problemsIn(String text) => [
  if (_secret.hasMatch(text)) 'looks like it holds a secret',
  if (_path.hasMatch(text)) 'holds a path from someone\'s computer',
  if (_mail.hasMatch(text)) 'holds a personal email address',
];
