import 'dart:io';

import 'package:arcane_ui_flutter/arcane_ui_flutter.dart';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/widgets.dart';
import 'package:iris_studio/studio.dart' show studioTextureSetup;

import 'textures.dart';

/// Runs before the editor so a failed fetch can be retried without a restart.
class TextureSetup extends StatefulWidget {
  final TextureSource source;
  final ValueChanged<DesktopTextures> ready;
  final bool dark;
  const TextureSetup(this.source, this.ready, {this.dark = true, super.key});

  @override
  State<TextureSetup> createState() => _TextureSetupState();
}

class _TextureSetupState extends State<TextureSetup> {
  String? error;
  bool loading = true;
  bool local = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load({bool choose = false}) async {
    setState(() {
      loading = true;
      local = choose;
    });
    try {
      final DesktopTextures result;
      if (choose) {
        final file = await openFile(
          acceptedTypeGroups: [
            const XTypeGroup(label: 'Resource pack', extensions: ['zip']),
          ],
        );
        if (file == null) {
          if (mounted) setState(() => loading = false);
          return;
        }
        result = await widget.source.choose(File(file.path));
      } else {
        result = await widget.source.automatic();
      }
      if (mounted) widget.ready(result);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        loading = false;
        error = switch (e) {
          FileSystemException() => 'Studio could not read or save the texture files. Check folder access and free space.',
          FormatException() when choose => e.message,
          _ when choose => 'The selected resource pack could not be read.',
          _ =>
            'Studio could not reach Mojang for Minecraft Java ${TextureSource.version} block textures.',
        };
      });
    }
  }

  @override
  Widget build(BuildContext context) => ArcaneApp(
    child: studioTextureSetup(
      dark: widget.dark,
      status: local
          ? 'Checking the selected resource pack'
          : 'Loading Minecraft Java ${TextureSource.version} textures',
      error: loading ? null : error,
      choose: () => _load(choose: true),
      retry: () => _load(),
    ),
  );
}
