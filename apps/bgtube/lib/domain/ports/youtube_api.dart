import '../models/video_ref.dart';
import '../models/youtube_content.dart';

/// YouTube Data API v3 (الطبقة الرسمية، D29). كل طلب يمر بالكاش وعدّاد الحصة.
/// الأخطاء `AppFailure`: notSignedIn، authExpired، searchQuotaExceeded (وعاء
/// البحث)، quotaExceeded (الوعاء العام)، insufficientPermissions، network،
/// rateLimited، apiFailed. [refresh] يتجاوز الكاش الصالح (سحب للتحديث فقط).
abstract interface class YouTubeApi {
  /// `search.list` (طلب من وعاء البحث: 100 يومياً) ثم مدد الفيديوهات دفعة واحدة
  /// (وحدة من الوعاء العام). كل صفحة طلب مستقل من وعاء البحث.
  Future<ApiPage<SearchResult>> search(String query, {String? pageToken});

  /// فيديوهات قناة عبر قائمة الرفع (وحدة لكل صفحة) لا عبر البحث.
  Future<ApiPage<VideoRef>> channelVideos(String channelId, {String? pageToken, bool refresh = false});

  /// أحدث فيديوهات اشتراكات المستخدم (الرئيسية). التكلفة في D29.
  Future<ApiPage<VideoRef>> subscriptionFeed({bool refresh = false});

  /// قوائم تشغيل المستخدم (`playlists.list?mine=true`، وحدة لكل صفحة من 50).
  Future<ApiPage<PlaylistSummary>> myPlaylists({String? pageToken, bool refresh = false});

  /// عناصر قائمة تشغيل (`playlistItems`، وحدة لكل 50) ثم مددها (وحدة). [ApiPage.total]
  /// من `pageInfo.totalResults`.
  Future<ApiPage<VideoRef>> playlistVideos(String playlistId, {String? pageToken, bool refresh = false});

  /// الفيديوهات التي أعجب بها المستخدم: قائمة الإعجابات (`relatedPlaylists.likes`)
  /// عبر playlistItems، وإن لم تتح فـ`videos.list?myRating=like` (D30).
  Future<ApiPage<VideoRef>> likedVideos({String? pageToken, bool refresh = false});

  /// قنوات اشتراكات المستخدم (`subscriptions.list?mine=true`، وحدة لكل 50).
  Future<ApiPage<ChannelSummary>> mySubscriptions({String? pageToken, bool refresh = false});

  /// اسم قناة المستخدم (`channels.list?mine=true`، وحدة). null إن لم تكن له قناة.
  Future<String?> myChannelTitle();

  /// «مختارة من يوتيوب» (الميزة 11، D31): `videos.list?chart=mostPopular` بمنطقة
  /// [regionCode] في حتى 3 تصنيفات تناسب الاستماع، وحدة لكل تصنيف. التصنيف الفاشل
  /// أو الفارغ يُسقط بصمت، وإن لم يبقَ شيء فالرواج العام. صفحة واحدة بلا رمز تالٍ.
  Future<ApiPage<VideoRef>> trendingForListening({required String regionCode, bool refresh = false});

  /// «لأنك استمعت إلى …»: حتى 3 قنوات من [seedVideoIds] (مرتّبة بالأحدث) وآخر مقاطع
  /// كل منها مستبعداً [exclude]. ≈ 5 وحدات. قنوات بلا مقاطع بعد الاستبعاد تُحذف.
  Future<ApiPage<ListenedChannelPicks>> listenedChannelPicks(
    List<String> seedVideoIds, {
    Set<String> exclude = const {},
    bool refresh = false,
  });

  /// تقدير الحصة لليوم الحالي (بتوقيت المحيط الهادئ).
  Future<QuotaUsage> quotaToday();
}
