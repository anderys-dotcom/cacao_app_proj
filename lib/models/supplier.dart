import 'package:cloud_firestore/cloud_firestore.dart';

import 'firestore_enums.dart';

class Supplier {
  const Supplier({
    required this.id,
    required this.name,
    this.phone,
    this.address,
    required this.isRegular,
    this.currentGrade,
    this.isApproved = false,
    this.approvedBy,
    this.approvedAt,
    this.approvalNote,
    this.defectRateBps,
    this.defectSampleCount,
    this.lastInspectionAt,
    this.supplierType = 'regular',
    this.isActive = true,
    this.contactNumber,
    this.notes,
    this.createdBy,
    this.createdAt,
    this.updatedAt,
    this.nameLower,
  });

  final String id;
  final String name;
  final String? phone;
  final String? address;
  final bool isRegular;
  final SupplierGrade? currentGrade;
  final bool isApproved;
  final String? approvedBy;
  final Timestamp? approvedAt;
  final String? approvalNote;
  final int? defectRateBps;
  final int? defectSampleCount;
  final Timestamp? lastInspectionAt;
  final String supplierType;
  final bool isActive;
  final String? contactNumber;
  final String? notes;
  final String? createdBy;
  final Timestamp? createdAt;
  final Timestamp? updatedAt;
  final String? nameLower;
  bool get isNonRegular => supplierType == 'non_regular';
  String? get displayContact => contactNumber ?? phone;

  factory Supplier.fromFirestore(
    DocumentSnapshot<Map<String, dynamic>> snapshot, [
    SnapshotOptions? options,
  ]) {
    final data = snapshot.data()!;
    return Supplier(
      id: snapshot.id,
      name: data['name'] == 'Walk-in'
          ? 'Non-regular supplier'
          : data['name'] as String,
      address: data['address'] as String?,
      phone: data['phone'] as String?,
      isRegular: data['isRegular'] as bool,
      isApproved: data['isApproved'] as bool? ?? false,
      approvedBy: data['approvedBy'] as String?,
      approvedAt: data['approvedAt'] as Timestamp?,
      approvalNote: data['approvalNote'] as String?,
      defectRateBps: data['defectRateBps'] as int?,
      defectSampleCount: data['defectSampleCount'] as int?,
      lastInspectionAt: data['lastInspectionAt'] as Timestamp?,
      currentGrade: data['currentGrade'] == null
          ? null
          : SupplierGrade.values.byWireValue(data['currentGrade'] as String),
      supplierType: data['supplierType'] as String? ?? 'regular',
      isActive: data['isActive'] as bool? ?? true,
      contactNumber: data['contactNumber'] as String?,
      notes: data['notes'] as String?,
      createdBy: data['createdBy'] as String?,
      createdAt: data['createdAt'] as Timestamp?,
      updatedAt: data['updatedAt'] as Timestamp?,
      nameLower: data['nameLower'] as String?,
    );
  }

  Map<String, dynamic> toFirestore() => {
    'name': name,
    'phone': phone,
    if (address != null) 'address': address,
    'isRegular': isRegular,
    'isApproved': isApproved,
    if (approvedBy != null) 'approvedBy': approvedBy,
    if (approvedAt != null) 'approvedAt': approvedAt,
    if (approvalNote != null) 'approvalNote': approvalNote,
    if (defectRateBps != null) 'defectRateBps': defectRateBps,
    if (defectSampleCount != null) 'defectSampleCount': defectSampleCount,
    if (lastInspectionAt != null) 'lastInspectionAt': lastInspectionAt,
    'currentGrade': currentGrade?.wireValue,
    'supplierType': supplierType,
    'isActive': isActive,
    if (contactNumber != null) 'contactNumber': contactNumber,
    if (notes != null) 'notes': notes,
    if (createdBy != null) 'createdBy': createdBy,
    if (createdAt != null) 'createdAt': createdAt,
    if (updatedAt != null) 'updatedAt': updatedAt,
    if (nameLower != null) 'nameLower': nameLower,
  };
}
