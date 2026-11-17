import 'package:material_ui/material_ui.dart';
import '../providers/avatar_config_provider.dart';
import '../widgets/avatar_editor_widget.dart';

class AvatarEditorPage extends StatefulWidget {
  const AvatarEditorPage({super.key});

  @override
  State<AvatarEditorPage> createState() => _AvatarEditorPageState();
}

class _AvatarEditorPageState extends State<AvatarEditorPage> {
  final AvatarConfigProvider _avatarProvider = AvatarConfigProvider();

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return Scaffold(
      backgroundColor: colorScheme.surface,
      body: AvatarEditorWidget(avatarProvider: _avatarProvider),
    );
  }
}
