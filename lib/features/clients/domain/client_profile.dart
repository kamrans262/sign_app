import 'package:flutter/foundation.dart';

@immutable
class ClientProfile {
  const ClientProfile({
    required this.id,
    required this.companyName,
    required this.companyType,
    required this.email,
    required this.phone,
    required this.jobCount,
    this.logoAsset, this.logoData, this.hasLogo = false,
    this.vatBasisPoints,
    this.fullName = '',
    this.address = '',
    this.notes = '',
    this.countryIsoCode = '',
    this.dialingCode = '',
    this.nationalPhoneNumber = '',
  });

  final String id;
  final String companyName;
  final String companyType;
  final String email;
  final String phone;
  final int jobCount;
  final String? logoAsset, logoData;
  final bool hasLogo;
  final int? vatBasisPoints;

  int? effectiveVat(int? defaultRate) => vatBasisPoints ?? defaultRate;
  final String fullName;
  final String address;
  final String notes;
  final String countryIsoCode;
  final String dialingCode;
  final String nationalPhoneNumber;

  /// Display a derived job count without mutating the stored client profile.
  ClientProfile withJobCount(int count) => ClientProfile(
    id: id,
    companyName: companyName,
    companyType: companyType,
    email: email,
    phone: phone,
    jobCount: count,
    logoAsset: logoAsset, logoData: logoData, hasLogo: hasLogo,
    vatBasisPoints: vatBasisPoints,
    fullName: fullName,
    address: address,
    notes: notes,
    countryIsoCode: countryIsoCode,
    dialingCode: dialingCode,
    nationalPhoneNumber: nationalPhoneNumber,
  );

  String get initials {
    final words = companyName.trim().split(RegExp(r'\s+'));
    if (words.isEmpty || words.first.isEmpty) return '?';
    return words.take(2).map((word) => word[0].toUpperCase()).join();
  }

  bool matches(String query) {
    final term = query.trim().toLowerCase();
    if (term.isEmpty) return true;
    return [
      companyName,
      companyType,
      email,
      phone,
      fullName,
      address,
    ].any((field) => field.toLowerCase().contains(term));
  }
}
