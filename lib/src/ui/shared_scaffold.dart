import 'package:dibh_demo/src/app_dependencies.dart';
import 'package:dibh_demo/src/core/models.dart';
import 'package:dibh_demo/src/ui/app_palette.dart';

String formatDibhTodayLabel(DateTime date) {
  const List<String> months = <String>[
    'January',
    'February',
    'March',
    'April',
    'May',
    'June',
    'July',
    'August',
    'September',
    'October',
    'November',
    'December',
  ];
  return 'Today, ${months[date.month - 1]} ${date.day}';
}

class DibhScreenBackground extends StatelessWidget {
  const DibhScreenBackground({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        Positioned.fill(
          child: Container(
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: <Color>[
                  Color(0xFFFFFDFC),
                  Color(0xFFFDF4EA),
                  Color(0xFFFFFEFD),
                ],
              ),
            ),
          ),
        ),
        Positioned(
          top: 110,
          left: 28,
          right: 28,
          child: IgnorePointer(
            child: Container(
              height: 520,
              decoration: BoxDecoration(
                gradient: RadialGradient(
                  colors: <Color>[
                    DibhPalette.primary.withValues(alpha: 0.30),
                    DibhPalette.primaryMuted.withValues(alpha: 0.0),
                  ],
                ),
              ),
            ),
          ),
        ),
        child,
      ],
    );
  }
}

class DibhProfileHeader extends StatelessWidget {
  const DibhProfileHeader({
    super.key,
    required this.userInfo,
    this.trailing,
    this.date,
  });

  final UserRegistration userInfo;
  final Widget? trailing;
  final DateTime? date;

  @override
  Widget build(BuildContext context) {
    final DateTime value = date ?? DateTime.now();
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: RichText(
            text: TextSpan(
              style: Theme.of(context).textTheme.headlineLarge?.copyWith(
                color: DibhPalette.textPrimary,
                fontWeight: FontWeight.w800,
                fontFamily: 'serif',
                height: 1.0,
              ),
              children: [
                TextSpan(text: userInfo.name),
                TextSpan(
                  text: ' (UserID: ${userInfo.participantId})',
                  style: const TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w500,
                    color: DibhPalette.textSecondary,
                    fontFamily: null,
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(width: 12),
        Column(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Text(
              formatDibhTodayLabel(value),
              style: const TextStyle(
                color: DibhPalette.textPrimary,
                fontWeight: FontWeight.w500,
                fontSize: 18,
              ),
            ),
            if (trailing != null) ...[const SizedBox(height: 10), trailing!],
          ],
        ),
      ],
    );
  }
}

class DibhPrimaryPillButton extends StatelessWidget {
  const DibhPrimaryPillButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon = Icons.arrow_forward_rounded,
    this.fillColor = Colors.black,
    this.foregroundColor = DibhPalette.primary,
  });

  final String label;
  final VoidCallback? onPressed;
  final IconData icon;
  final Color fillColor;
  final Color foregroundColor;

  @override
  Widget build(BuildContext context) {
    final bool enabled = onPressed != null;
    return InkWell(
      onTap: onPressed,
      borderRadius: BorderRadius.circular(999),
      child: AnimatedOpacity(
        duration: const Duration(milliseconds: 180),
        opacity: enabled ? 1.0 : 0.5,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 14),
          decoration: BoxDecoration(
            color: fillColor,
            borderRadius: BorderRadius.circular(999),
            boxShadow: <BoxShadow>[
              BoxShadow(
                color: fillColor.withValues(alpha: 0.14),
                blurRadius: 22,
                offset: const Offset(0, 10),
              ),
            ],
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(
                child: Text(
                  label,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: foregroundColor,
                    fontWeight: FontWeight.w700,
                    fontSize: 18,
                  ),
                ),
              ),
              const SizedBox(width: 14),
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(color: foregroundColor, width: 1.6),
                ),
                child: Icon(icon, color: foregroundColor, size: 24),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class GuidedPageScaffold extends StatelessWidget {
  final String appBarTitle;
  final String stepLabel;
  final String title;
  final String subtitle;
  final UserRegistration? userInfo;
  final List<Widget> children;
  final List<Widget>? appBarActions;
  final Color? overlayColor;
  final double overlayOpacity;

  const GuidedPageScaffold({
    super.key,
    required this.appBarTitle,
    required this.stepLabel,
    required this.title,
    required this.subtitle,
    this.userInfo,
    required this.children,
    this.appBarActions,
    this.overlayColor,
    this.overlayOpacity = 0.0,
  });

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(appBarTitle),
        actions: appBarActions,
        backgroundColor: Colors.transparent,
      ),
      extendBodyBehindAppBar: true,
      body: DibhScreenBackground(
        child: Stack(
          children: [
            if (overlayColor != null && overlayOpacity > 0)
              Positioned.fill(
                child: IgnorePointer(
                  child: Container(
                    color: overlayColor!.withValues(alpha: overlayOpacity),
                  ),
                ),
              ),
            SafeArea(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(22, 28, 22, 28),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (userInfo != null) ...[
                      DibhProfileHeader(userInfo: userInfo!),
                      const SizedBox(height: 22),
                    ],
                    Align(
                      alignment: Alignment.centerLeft,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 6,
                        ),
                        decoration: BoxDecoration(
                          color: DibhPalette.surfaceStrong.withValues(
                            alpha: 0.72,
                          ),
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          stepLabel,
                          style: const TextStyle(
                            color: DibhPalette.primaryDeep,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 18),
                    Text(
                      title,
                      style: const TextStyle(
                        fontSize: 28,
                        fontWeight: FontWeight.w800,
                        color: DibhPalette.textPrimary,
                        height: 1.05,
                        fontFamily: 'serif',
                      ),
                    ),
                    const SizedBox(height: 10),
                    Text(
                      subtitle,
                      style: const TextStyle(
                        fontSize: 16,
                        color: DibhPalette.textSecondary,
                        height: 1.5,
                      ),
                    ),
                    const SizedBox(height: 24),
                    ...children,
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class SectionPanel extends StatelessWidget {
  final String title;
  final String? subtitle;
  final Widget child;

  const SectionPanel({
    super.key,
    required this.title,
    this.subtitle,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: DibhPalette.surface,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: DibhPalette.border),
        boxShadow: [
          BoxShadow(
            color: DibhPalette.primary.withValues(alpha: 0.07),
            blurRadius: 18,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: const TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w700,
              color: DibhPalette.textPrimary,
            ),
          ),
          if (subtitle != null) ...[
            const SizedBox(height: 6),
            Text(
              subtitle!,
              style: const TextStyle(
                fontSize: 14,
                color: DibhPalette.textSecondary,
              ),
            ),
          ],
          const SizedBox(height: 14),
          child,
        ],
      ),
    );
  }
}

class MetricTile extends StatelessWidget {
  final String label;
  final String value;
  final String? subtitle;

  const MetricTile({
    super.key,
    required this.label,
    required this.value,
    this.subtitle,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: DibhPalette.surfaceSoft,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: DibhPalette.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: const TextStyle(
              fontSize: 12,
              color: DibhPalette.textSecondary,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            value,
            style: const TextStyle(
              fontSize: 24,
              fontWeight: FontWeight.w700,
              color: DibhPalette.textPrimary,
            ),
          ),
          if (subtitle != null) ...[
            const SizedBox(height: 4),
            Text(
              subtitle!,
              style: const TextStyle(
                fontSize: 12,
                color: DibhPalette.textSecondary,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class InfoBadge extends StatelessWidget {
  final IconData icon;
  final String text;

  const InfoBadge({super.key, required this.icon, required this.text});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.30),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: Colors.white.withValues(alpha: 0.20)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 18, color: DibhPalette.primaryDeep),
          const SizedBox(width: 8),
          Text(
            text,
            style: const TextStyle(
              color: DibhPalette.primaryDeep,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

class SheetNumberField extends StatelessWidget {
  final TextEditingController controller;
  final String label;
  final String? helper;
  final bool signed;

  const SheetNumberField({
    super.key,
    required this.controller,
    required this.label,
    this.helper,
    this.signed = false,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: TextField(
        controller: controller,
        keyboardType: TextInputType.numberWithOptions(
          decimal: true,
          signed: signed,
        ),
        decoration: InputDecoration(labelText: label, helperText: helper),
      ),
    );
  }
}
