/// Source information gathered by Create Quote. This is NOT an AI-generated
/// quote, invoice, priced line item, or saved document.
enum QuoteInputMethod { voice, text, handwrittenPhoto }

class QuoteDraftInput {
  const QuoteDraftInput({
    required this.method,
    required this.createdAt,
    this.clientId,
    this.jobId,
    this.companyId,
    this.clientName,
    this.clientEmail,
    this.clientPhone,
    this.clientAddress,
    this.sourceNoteId,
    this.description,
    this.clarification,
    this.audioPath,
    this.photoPath,
    this.photoEstimate = false,
  });

  final QuoteInputMethod method;
  final DateTime createdAt;
  final String? clientId;
  final String? jobId;
  /// The currently selected issuing company, when known.
  final String? companyId;
  final String? clientName;
  final String? clientEmail;
  final String? clientPhone;
  final String? clientAddress;
  final String? sourceNoteId;
  final String? description;
  /// Added follow-up work details; original text/audio/photo remains intact.
  final String? clarification;
  final String? audioPath;
  final String? photoPath;
  /// Explicit opt-in to indicative Swiss CHF pricing (not handwritten extraction).
  final bool photoEstimate;
}
