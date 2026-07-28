import 'package:dibh_demo/src/app_dependencies.dart';
import 'package:dibh_demo/src/core/dibh_core.dart';
import 'package:dibh_demo/src/pages/demographic_questionnaire_page.dart';
import 'package:dibh_demo/src/ui/app_palette.dart';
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
        builder: (BuildContext context) => DemographicQuestionnairePage(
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
      title: 'Create the Participant Profile',
      subtitle:
          'Register the participant first, then continue into the onboarding survey so every setup step and recorded session stays tied to the correct profile.',
      children: [
        SectionPanel(
          title: 'Participant Information',
          subtitle:
              'Enter the participant details before the demographic survey and training setup begin.',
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
                  color: DibhPalette.surfaceSoft,
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: DibhPalette.border),
                ),
                child: const Text(
                  'This information will be associated with the onboarding survey, setup flow, and recorder CSV.',
                  style: TextStyle(
                    fontSize: 14,
                    color: DibhPalette.textSecondary,
                  ),
                ),
              ),
              const SizedBox(height: 18),
              FilledButton(
                onPressed: _continue,
                child: const Text('Continue to Questionnaire'),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
