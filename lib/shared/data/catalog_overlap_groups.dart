import '../models/overlap_group.dart';
import '../models/subscription.dart';
import '../models/subscription_category.dart';

/// Curated functional overlap groups for catalog services.
///
/// Only services that genuinely serve the same purpose share a group.
/// Services that look similar but are not substitutes stay **ungrouped** and
/// never count as overlaps, for example:
/// - YouTube Premium (ad-free video plus music) next to video streaming
/// - console subscriptions (Xbox, PlayStation, Nintendo are platform-bound)
/// - Adobe Creative Cloud and Lightroom (one contains the other; not an
///   overlap of alternatives)
/// - fitness trackers, gyms and learning platforms (different products)
///
/// Keyed by catalog id (`assets/data/subscription_catalog.json`). Tests
/// check that every id exists in the catalog and matches the group's
/// category. Kept in the app rather than in the generated catalog so the
/// catalog assets don't need regenerating.
abstract final class CatalogOverlapGroups {
  static const Map<String, OverlapGroup> byCatalogId = {
    // Video streaming
    'netflix': OverlapGroup.videoStreaming,
    'disney-plus': OverlapGroup.videoStreaming,
    'hbo-max': OverlapGroup.videoStreaming,
    'prime-video': OverlapGroup.videoStreaming,
    'apple-tv-plus': OverlapGroup.videoStreaming,
    'hulu': OverlapGroup.videoStreaming,
    'paramount-plus': OverlapGroup.videoStreaming,
    'peacock': OverlapGroup.videoStreaming,
    'crunchyroll': OverlapGroup.videoStreaming,
    'viaplay': OverlapGroup.videoStreaming,
    'tv2-play': OverlapGroup.videoStreaming,
    // Music streaming
    'spotify': OverlapGroup.musicStreaming,
    'apple-music': OverlapGroup.musicStreaming,
    'youtube-music': OverlapGroup.musicStreaming,
    'tidal': OverlapGroup.musicStreaming,
    'deezer': OverlapGroup.musicStreaming,
    'soundcloud': OverlapGroup.musicStreaming,
    // AI assistants
    'chatgpt': OverlapGroup.aiAssistant,
    'claude': OverlapGroup.aiAssistant,
    'gemini': OverlapGroup.aiAssistant,
    'perplexity': OverlapGroup.aiAssistant,
    'mistral': OverlapGroup.aiAssistant,
    // AI coding assistants
    'cursor': OverlapGroup.codingAssistant,
    'github-copilot': OverlapGroup.codingAssistant,
    // Cloud storage
    'icloud-plus': OverlapGroup.cloudStorage,
    'google-one': OverlapGroup.cloudStorage,
    'dropbox': OverlapGroup.cloudStorage,
    'onedrive': OverlapGroup.cloudStorage,
    'proton-drive': OverlapGroup.cloudStorage,
    // Office suites
    'microsoft-365': OverlapGroup.officeSuite,
    'google-workspace': OverlapGroup.officeSuite,
    // Note-taking
    'notion': OverlapGroup.noteTaking,
    'evernote': OverlapGroup.noteTaking,
    'obsidian': OverlapGroup.noteTaking,
    // VPNs
    'nordvpn': OverlapGroup.vpn,
    'expressvpn': OverlapGroup.vpn,
    'proton-vpn': OverlapGroup.vpn,
    'surfshark': OverlapGroup.vpn,
    // Password managers
    '1password': OverlapGroup.passwordManager,
    'bitwarden': OverlapGroup.passwordManager,
    // Meditation
    'headspace': OverlapGroup.meditation,
    'calm': OverlapGroup.meditation,
    // Audiobooks
    'storytel': OverlapGroup.audiobooks,
    'audible': OverlapGroup.audiobooks,
  };

  /// Custom subscriptions (no catalog id) keep the Phase 4 behaviour: in
  /// these categories they join the category's main group.
  static const Map<SubscriptionCategory, OverlapGroup> customFallback = {
    SubscriptionCategory.music: OverlapGroup.musicStreaming,
    SubscriptionCategory.entertainment: OverlapGroup.videoStreaming,
    SubscriptionCategory.cloudStorage: OverlapGroup.cloudStorage,
  };

  /// The overlap group of [subscription], or `null` when it has none.
  ///
  /// Catalog services use their curated group; a catalog service without a
  /// group never overlaps. Custom subscriptions fall back to
  /// [customFallback] by category.
  static OverlapGroup? of(Subscription subscription) {
    final catalogId = subscription.catalogId;
    if (catalogId != null) return byCatalogId[catalogId];
    return customFallback[subscription.category];
  }
}
