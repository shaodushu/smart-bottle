import '../../config/app_config.dart';
import '../../models/voice.dart';

abstract interface class VoiceProcessor {
  Future<void> preview(VoiceDraft draft);

  Future<void> review(VoiceDraft draft);
}

class MockVoiceProcessor implements VoiceProcessor {
  const MockVoiceProcessor({
    this.previewDelay = AppConfig.mockVoicePreview,
    this.reviewDelay = AppConfig.mockVoiceReview,
  });

  final Duration previewDelay;
  final Duration reviewDelay;

  @override
  Future<void> preview(VoiceDraft draft) => Future<void>.delayed(previewDelay);

  @override
  Future<void> review(VoiceDraft draft) => Future<void>.delayed(reviewDelay);
}
