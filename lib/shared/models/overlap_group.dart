import 'subscription_category.dart';

/// Services that serve the **same purpose**, so having several may be worth
/// reviewing. Groups are narrower than categories: two entertainment
/// services are not interchangeable just because they share a category
/// (YouTube Premium is not a substitute for Netflix), so only curated groups
/// count as overlaps. See `CatalogOverlapGroups`.
enum OverlapGroup {
  videoStreaming(SubscriptionCategory.entertainment, 'video streaming'),
  musicStreaming(SubscriptionCategory.music, 'music streaming'),
  aiAssistant(SubscriptionCategory.aiTools, 'AI assistant'),
  codingAssistant(SubscriptionCategory.aiTools, 'AI coding assistant'),
  cloudStorage(SubscriptionCategory.cloudStorage, 'cloud storage'),
  officeSuite(SubscriptionCategory.productivity, 'office suite'),
  noteTaking(SubscriptionCategory.productivity, 'note-taking'),
  vpn(SubscriptionCategory.security, 'VPN'),
  passwordManager(SubscriptionCategory.security, 'password manager'),
  meditation(SubscriptionCategory.health, 'meditation'),
  audiobooks(SubscriptionCategory.reading, 'audiobook');

  const OverlapGroup(this.category, this.noun);

  /// The category every member belongs to.
  final SubscriptionCategory category;

  /// Lower-case noun used in copy, e.g. "3 video streaming services".
  final String noun;
}
