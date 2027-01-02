import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:novadrop_ui/core/paths.dart';

/// Compares `novadropd --print-paths` (Go `internal/appdirs`) against
/// `NovaDropPaths.resolve()` (Dart `lib/core/paths.dart`) across multiple
/// environments: XDG vars explicitly set, XDG vars unset, and portable mode.
void main() {
  test(
    'NovaDropPaths matches novadropd --print-paths under XDG set, unset, and portable',
    () async {
      if (!Platform.isLinux) {
        return;
      }

      final repoRoot = Directory.current.parent.path;
      final tmpDir = await Directory.systemTemp.createTemp('novadrop-paths-');
      addTearDown(() async {
        if (tmpDir.existsSync()) {
          await tmpDir.delete(recursive: true);
        }
      });

      final daemonBin = '${tmpDir.path}/novadropd';
      final buildRes = await Process.run(
        'go',
        <String>['build', '-o', daemonBin, './cmd/novadropd'],
        workingDirectory: repoRoot,
        environment: <String, String>{...Platform.environment, 'CGO_ENABLED': '0'},
      );
      expect(
        buildRes.exitCode,
        0,
        reason: 'go build novadropd failed: ${buildRes.stderr}',
      );

      final fakeHome = Directory('${tmpDir.path}/home')..createSync();
      final xdgCfg = Directory('${tmpDir.path}/xdg-cfg')..createSync();
      final xdgData = Directory('${tmpDir.path}/xdg-data')..createSync();
      final xdgState = Directory('${tmpDir.path}/xdg-state')..createSync();
      final xdgRun = Directory('${tmpDir.path}/xdg-run')..createSync();

      File('${xdgCfg.path}/user-dirs.dirs').writeAsStringSync(
        'XDG_DOWNLOAD_DIR="\$HOME/MyLinuxDownloads"\n',
      );

      Future<Map<String, dynamic>> runGoPrintPaths(
        Map<String, String> env,
      ) async {
        final res = await Process.run(
          daemonBin,
          const <String>['--print-paths'],
          environment: env,
          includeParentEnvironment: false,
        );
        expect(res.exitCode, 0, reason: 'novadropd stderr: ${res.stderr}');
        return jsonDecode(res.stdout.toString()) as Map<String, dynamic>;
      }

      // Case 1: All XDG variables set + custom user-dirs.dirs
      final envSet = <String, String>{
        'PATH': Platform.environment['PATH'] ?? '/usr/bin:/bin',
        'HOME': fakeHome.path,
        'XDG_CONFIG_HOME': xdgCfg.path,
        'XDG_DATA_HOME': xdgData.path,
        'XDG_STATE_HOME': xdgState.path,
        'XDG_RUNTIME_DIR': xdgRun.path,
      };
      final goSet = await runGoPrintPaths(envSet);
      final dartSet = NovaDropPaths.resolve(
        executablePath: daemonBin,
        env: envSet,
        isLinuxOverride: true,
        isWindowsOverride: false,
      ).toJson();
      expect(dartSet, equals(goSet));

      // Case 2: All XDG variables unset (fallback ~/.config, ~/.local/share,
      // ~/.local/state, /tmp/novadrop-<uid>, ~/Downloads)
      final envUnset = <String, String>{
        'PATH': '/nonexistent',
        'HOME': fakeHome.path,
      };
      final goUnset = await runGoPrintPaths(envUnset);
      final dartUnset = NovaDropPaths.resolve(
        executablePath: daemonBin,
        env: envUnset,
        isLinuxOverride: true,
        isWindowsOverride: false,
        xdgUserDirDownloadOutput: '',
      ).toJson();
      expect(dartUnset, equals(goUnset));

      // Case 3: Portable mode (portable.flag next to executable)
      final portableFlag = File('${tmpDir.path}/portable.flag')
        ..writeAsStringSync('portable\n');
      expect(portableFlag.existsSync(), isTrue);
      final goPortable = await runGoPrintPaths(envSet);
      final dartPortable = NovaDropPaths.resolve(
        executablePath: daemonBin,
        env: envSet,
        isLinuxOverride: true,
        isWindowsOverride: false,
      ).toJson();
      expect(dartPortable['portable'], isTrue);
      expect(dartPortable, equals(goPortable));
    },
  );
}
