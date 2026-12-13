import 'package:cloud_firestore/cloud_firestore.dart';

import 'firestore_enums.dart';

class RequisitionReview {
  const RequisitionReview({
    required this.id,
    required this.decision,
    required this.reviewerName,
    required this.recordedBy,
    required this.scanIds,
    required this.remarks,
    required this.decidedAt,
    this.recordedOnBehalfOfManager = false,
  });

  final String id;
  final ReviewDecision decision;
  final String reviewerName;
  final String recordedBy;
  final List<String> scanIds;
  final String remarks;
  final Timestamp decidedAt;
  final bool recordedOnBehalfOfManager;

  factory RequisitionReview.fromFirestore(
    DocumentSnapshot<Map<String, dynamic>> snapshot, [
    SnapshotOptions? options,
  ]) {
    final data = snapshot.data()!;
    return RequisitionReview(
      id: snapshot.id,
      decision: ReviewDecision.values.byWireValue(data['decision'] as String),
      reviewerName: data['reviewerName'] as String,
      recordedBy: data['recordedBy'] as String,
      scanIds: List<String>.from(data['scanIds'] as List),
      remarks: data['remarks'] as String,
      decidedAt: data['decidedAt'] as Timestamp,
      recordedOnBehalfOfManager:
          data['recordedOnBehalfOfManager'] as bool? ?? false,
    );
  }

  Map<String, dynamic> toFirestore() => {
    'decision': decision.wireValue,
    'reviewerName': reviewerName,
    'recordedBy': recordedBy,
    'scanIds': scanIds,
    'remarks': remarks,
    'decidedAt': decidedAt,
    if (recordedOnBehalfOfManager) 'recordedOnBehalfOfManager': true,
  };
}
