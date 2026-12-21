import 'package:flutter/material.dart';

/// Reasons a user can report a vent or reply for moderation review.
///
/// [key] is persisted in Firestore under `reports.reason`, so never rename
/// an existing key.
enum ReportReason {
  harassment(
    'harassment',
    'Harassment or naming someone',
    Icons.person_off_outlined,
  ),
  doxxing(
    'doxxing',
    'Personal info or doxxing',
    Icons.privacy_tip_outlined,
  ),
  spam(
    'spam',
    'Spam or self-promotion',
    Icons.campaign_outlined,
  ),
  selfHarm(
    'self_harm',
    'Self-harm concern',
    Icons.health_and_safety_outlined,
  ),
  hateAbuse(
    'hate_abuse',
    'Hate speech or threats',
    Icons.gpp_bad_outlined,
  ),
  other(
    'other',
    'Something else',
    Icons.flag_outlined,
  );

  const ReportReason(this.key, this.label, this.icon);

  final String key;
  final String label;
  final IconData icon;

  static ReportReason? fromKey(Object? key) {
    if (key is! String) return null;
    for (final reason in ReportReason.values) {
      if (reason.key == key) return reason;
    }
    return null;
  }
}
