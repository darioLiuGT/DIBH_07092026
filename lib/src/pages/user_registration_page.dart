import 'package:dibh_demo/src/app_dependencies.dart';
import 'package:dibh_demo/src/app_shell.dart';
import 'package:dibh_demo/src/core/dibh_core.dart';
import 'package:dibh_demo/src/ui/shared_scaffold.dart';

class UserRegistrationPage extends StatefulWidget {
  const UserRegistrationPage({super.key});

  @override
  State<UserRegistrationPage> createState() => _UserRegistrationPageState();
}

class _UserRegistrationPageState extends State<UserRegistrationPage> {
  final TextEditingController _nameController = TextEditingController();
  final TextEditingController _participantIdController =
      TextEditingController();

  @override
  void dispose() {
    _nameController.dispose();
    _participantIdController.dispose();
    super.dispose();
  }

  Future<void> _continue() async {
    final String name = _nameController.text.trim();
    final String participantId = _participantIdController.text.trim();
    if (name.isEmpty || participantId.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Please enter both the user name and participant ID.'),
        ),
      );
      return;
    }

    final UserRegistration userInfo = UserRegistration(
      name: name,
      participantId: participantId,
    );
    final ParticipantProfile participantProfile =
        await ParticipantService.createParticipantProfile(participantId, name);
    await persistCurrentUserSession(
      userInfo: UserRegistration(
        name: participantProfile.displayName,
        participantId: participantProfile.participantId,
      ),
      fallbackRegisteredAt: participantProfile.studyStartDate,
    );
    await ParticipantService.setCurrentParticipant(participantId);
    final PersistedUserSession? persistedSession =
        await CurrentUserStore.loadCurrentUser();
    if (!mounted) return;

    Navigator.of(context).pushReplacement(
      MaterialPageRoute<void>(
        builder: (BuildContext context) => MainAppShell(
          userInfo: userInfo,
          registeredAt: persistedSession?.registeredAt ?? DateTime.now(),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return GuidedPageScaffold(
      appBarTitle: 'Page 1: Registration',
      stepLabel: 'Step 1 of 6',
      title: 'Register This Session',
      subtitle:
          'Collect the participant details first so every setup step and recorded CSV file stays tied to the correct user.',
      children: [
        SectionPanel(
          title: 'Participant Information',
          subtitle: 'Enter the participant details before moving into setup.',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                controller: _nameController,
                textCapitalization: TextCapitalization.words,
                decoration: const InputDecoration(
                  labelText: 'User name',
                  prefixIcon: Icon(Icons.person_outline),
                ),
              ),
              const SizedBox(height: 14),
              TextField(
                controller: _participantIdController,
                decoration: const InputDecoration(
                  labelText: 'Registration / participant ID',
                  prefixIcon: Icon(Icons.badge_outlined),
                ),
              ),
              const SizedBox(height: 18),
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: const Color(0xFFF8FAFC),
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: const Color(0xFFD9E3F0)),
                ),
                child: const Text(
                  'This information will be associated with the setup flow and included in the recorder CSV.',
                  style: TextStyle(fontSize: 14, color: Colors.black54),
                ),
              ),
              const SizedBox(height: 18),
              FilledButton(
                onPressed: _continue,
                child: const Text('Continue to Page 2'),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
