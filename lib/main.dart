import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:video_player_platform_interface/video_player_platform_interface.dart';

import 'src/app/app.dart';
import 'src/rust/frb_generated.dart';
import 'src/video/linux_video.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await RustLib.init();
  // Für Linux bringt `video_player` keinen Spieler mit.
  if (Platform.isLinux) VideoPlayerPlatform.instance = LinuxVideoPlayer();
  runApp(const ProviderScope(child: MessengerApp()));
}
