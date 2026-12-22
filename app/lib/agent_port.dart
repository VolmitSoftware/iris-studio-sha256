import 'atlas.dart';
import 'noise.dart';
import 'pack.dart';
import 'resources.dart';
import 'schema.dart';

/// A grant is tied to one open editor. No paths outside the pack, application
/// credentials, pairing actions, publication or server controls are exposed.
class AgentDraft {
  final Atlas atlas;
  final Schemas schemas;
  final NoiseAtlas noise;
  final Pack Function() current;
  final ResourceIndex Function() index;
  final Json Function() selection;
  final Future<String?> Function(Pack before, Pack after)? edit;
  final void Function(String path, String section) reveal;

  const AgentDraft({
    required this.atlas,
    required this.schemas,
    required this.noise,
    required this.current,
    required this.index,
    required this.selection,
    required this.reveal,
    this.edit,
  });
}

abstract interface class AgentPort {
  String get command;
  String get status;
  bool get editing;
  bool get active;
  void start(AgentDraft draft);
  void stop();
}
