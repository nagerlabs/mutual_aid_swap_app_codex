# Elver geliştirme devri

Bu not 48d2f2a sürümündeki durumu özetler. Yeni bir sohbette önce mevcut dalı, son commit’i ve kaydedilmemiş değişiklikleri kontrol et. Daha yeni değişiklikler varsa kodu esas al. Her büyük paketin sonunda yalnızca değişen bilgileri güncelle.

## Çalışma alanı ve sınırlar

- [GitHub deposu](https://github.com/nagerlabs/mutual_aid_swap_app_codex) içinde `codex/elver-redesign` dalında çalış. Yerel klasör adı `mutual_aid_swap_app_codex`. Mevcut kopyayı kullan, kullanıcının değişikliklerini koru.
- Geliştirme ve deneme ortamı [elver-codex.web.app](https://elver-codex.web.app/). Firebase proje kimliği ve Hosting site adı `elver-codex`. Önce `.firebaserc` ve `firebase.json` ile doğrula.
- Orijinal `mutual_aid_swap_app_meta` deposuna ve `elver.web.app` ortamına dokunma. Eski betiklerde başka çalışma dizinleri var. Özellikle `tool/build_web.ps1` dizin değiştiriyor. Komutları doğrulanmış depo kökünden çalıştır.
- Web öncelikli. Android doğrulamasını kullanıcı isteyene kadar ertele. Android uygulama kimliği `com.elver`. Marka iletişim adresi `nagerlabs@gmail.com`.
- Kullanıcıyla Türkçe konuş. Ürün ve tasarım kararlarında inisiyatif al. Kullanıcının önerilerini bağımsız değerlendir, katılmadığın noktaları gerekçelendir. Önemli varsayımları ve doğrulanmayan noktaları belirt.

## Ürün ve tasarım

Elver, komşuların yardım isteği veya teklif yayımlayabildiği, topluluklara katıldığı ve yardımlaşmayı sohbet üzerinden planladığı bir uygulama. İlk hedef Eindhoven ve çevresi, özellikle yeni taşınanlar ve ASML çevresindeki uluslararası çalışanlar. ASML ile resmî ortaklık varsayma. Öncelik gerçek yerel katılım ve tekrar kullanım. Gelir modeli henüz karara bağlanmadı.

- Sıcak mahalle illüstrasyonları, kırık beyaz zemin, koyu yeşil ana eylemler ve turuncu vurgular kullan. Ana sayfadaki yuvarlak seçim düğmelerini, güncel Elver logosunu ve tutarlı yazı tipini koru. Yeni görseller ve kapsamlı yeniden tasarımlar serbest.
- Önce 350–390 piksel mobil web görünümünü, ardından geniş ekranı düşün. Kontrastı, büyük metni, uzun çevirileri, klavye açıkken kullanılabilirliği ve koyu temayı gözet.
- Türkçe, İngilizce, Hollandaca ve Almanca birlikte güncellenir. Metin kaynağı `lib/l10n/app_{tr,en,nl,de}.arb`. Üretilen Dart çeviri dosyalarını elle değiştirme.
- Demo içerikleri açıkça ayırt edilsin. Örnek ilanlar Hollanda odaklı ve İngilizce veya Türkçe olsun. Gerçek ortamda sahte ilan, kullanıcı, puan veya etkinlik üretme. Öneriler yapay zekâ gerektirmeyen, açıklanabilir kurallara dayanıyor.
- E-posta doğrulaması kimlik doğrulaması anlamına gelmez. Tam adresleri herkese açık gösterme. Engelleme, üyelik, arşiv görünürlüğü ve karşılıklı sohbet açma onaylarını koru.

## Kod haritası

Flutter ve Dart, Riverpod, Firebase Auth, Cloud Firestore ve Firebase Hosting kullanılıyor. Ana giriş noktaları aşağıda.

| Alan | Dosyalar |
| --- | --- |
| Veri ve demo | `lib/core/providers.dart`, `lib/core/repositories/`, `lib/core/demo/demo_store.dart` |
| Ana akış ve profil | `lib/ui/screens/home_screen.dart`, `lib/ui/widgets/profile_activity.dart`, `lib/ui/screens/my_reviews_screen.dart` |
| Görsel sistem | `lib/core/theme/app_theme.dart`, `lib/ui/widgets/elver_feed.dart`, `lib/ui/widgets/neighbourhood_feed.dart` |
| Şehre yeni gelenler | `lib/ui/screens/arrival_screen.dart`, `lib/core/arrival_recommendations.dart`, `lib/core/local_groups.dart`, `lib/ui/screens/communities_screen.dart` |
| Davet ve haftalık keşif | `lib/core/invite.dart`, `lib/core/weekly_digest.dart`, `lib/ui/screens/weekly_screen.dart` |
| Sohbet ve bildirimler | `lib/core/inbox.dart`, `lib/ui/screens/notifications_screen.dart`, `lib/ui/screens/chat_screen.dart`, `lib/ui/screens/group_chat_screen.dart` |
| İzinler ve testler | `firestore.rules`, `scripts/emulator_reviews.mjs`, `test/web_journey_test.dart`, `test/package_c_test.dart`, `test/local_groups_test.dart` |

## Son durum

- İlan detayları, başvuru taslakları, harita ve alan araması, buluşma önerileri, davet ekranları ve profil güven açıklamaları geliştirildi.
- `fc26ea0` bildirimlerden ilgili sohbete geçişi ve yanıt bekleyen başvuruları düzenledi.
- `99d39cf` tamamlanan sohbetlerde iki tarafa ayrı ayrı puan verme ve başarısız kaydı yeniden deneme imkânı ekledi.
- `e21c39b` alınan ve verilen değerlendirmeleri ayırdı. Puansız tamamlamada bildirim kuralı düzeltildi ve test projesine yayımlandı. Yerel emülatörde 10 bildirim ve 4 değerlendirme sorgusu kontrolü geçti.
- `7396d1b` ana sayfa ve davet bağlantısı için ortak topluluk keşfi, şehir ve onaysız katılım filtreleri, cihazda hesap ve şehre göre son konu tercihi ekledi. Test sitesindeki web dosyaları derlemeyle eşleşti. Analiz temizdi. 482 test ilk turda, kalan 4 test ekran kaydırma adımı düzeltildikten sonra geçti.

- `352811e` davet ve ilk hafta rehberinde şehir ve konu takibini mevcut kayıtlı aramalara ekledi. Kayıtlı aramadan ilgili rehbere dönülebiliyor. Gerçek hesapların kendi eşleşme bildirimlerini engelleyen kontrol ve demoda arama kimliklerinin kaybolması düzeltildi. Aynı ilan için ortak bildirim kimliği kullanılıyor. Firestore kuralları ve web sürümü test projesine yayımlandı. Sunulan index.html ve main.dart.js derlemeyle eşleşti. Emülatörde 23 kontrol geçti. Analiz temiz, 479 test ilk turda, 12 test kaydırma adımı düzeltildikten sonra geçti.

- `3c5a59b` ana akışta önbellek ve sunucu yanıtlarını ayırdı. Eski sayfalarda hata olursa tekrar denenebilir. Eksik herkese açık sayfalarda kayıtlı arama kontrolü ertelenir. Eşit zamanlı ilanlar için `lastCheckedId` kullanılır. Rehberde büyük yazı ve dar ekran düzeni iyileştirildi. Analiz temiz, 496 test ve emülatörde 27 kontrol geçti. Firestore kuralları ve web sürümü test projesine yayımlandı. Sunulan index.html ve main.dart.js derlemeyle eşleşti.

- `f00fc83` başvuru notu ve ilk özel mesaj için düzenlenebilir örnekler, bekleyen başvurularda kendi notunu görüntüleme, bildirimden veya Bağlantılar’dan ilgili başvuruyu öne çıkarma ekledi. Uzun notlar mesajlarla kayıyor. Başvuru taslakları sekme belleğinde hesap ve ilan içeriğine göre tutuluyor (en fazla 20, yenileyince silinir). Analiz temiz, 504 test ilk turda, 4 dilde uzun notun altına kaydırma adımı düzeltilince kalan 4 test de geçti. Test sitesindeki index.html ve main.dart.js derlemeyle eşleşti.

- `a2e69aa` eski bildirimlerden ve Bağlantılar’dan ilk sayfada bulunmayan kayıtları açıyor. `lib/core/focused_pages.dart` hedef kaydı yalnızca ilgili ekran için sayfalara ekliyor. Başvuru kimliği olmayan eski bildirimlerde üretimde ilan ve başvuran kimlikleri kullanılıyor. İzin kaybında veya silinmiş kayıtta geri dönüş ve yeniden deneme eklendi. Analiz temiz, toplam 520 test geçti (512 ilk turda, 8 hedefli kontrollerde). Test sitesindeki index.html ve main.dart.js derlemeyle eşleşti.

- `d9d52f2` İlanlarım’a ilan bazlı canlı başvuru inceleme ve durum filtreleri ekledi. `lib/core/owner_actions.dart` sohbetten ve karttan seçimi, son yerde bekleme listesine geçişi ve kapatma sonrası kalan başvuruları yönetir. Sekizli işlemlerde durumlar yeniden kontrol edilir. Kısmi hatada yalnızca kalanlar tekrar denenebilir. 530 Flutter testi ve 34 emülatör kontrolü geçti, analiz temiz. Firestore kuralları değişmedi. Test sitesindeki index.html ve main.dart.js derlemeyle eşleşti.
- `d06b4e4` İlanlarım’da süresi dolan, kapalı veya tamamlanan ilanı önizlemeli yeni bir ilana kopyalar. Eski başvurular, katılımcılar ve sohbetler önceki ilanda kalır. Tarih, fotoğraflar ve otomatik yenileme kopyalanmaz. Genel taslak korunur. Otomatik yenileme ise aynı ilanın güncel durumunu işlem içinde denetler ve katılımcıları korur. İlan sahibinin süre sonu işlemi tüm başvuru sayfalarını kapsar. Analiz temiz, 536 test geçti (532 ilk tur, dört dilde 4 hedefli tekrar). Test sitesinde index.html ve main.dart.js derlemeyle eşleşti.
- `ef19ea2` yeni grup iptallerini `cancelled` olarak saklar. Eski `closed` kayıtlarını iptal sayma. Grup sohbeti salt okunur kalır. İptal bildirimi hatasında sonuç mesajından yalnızca eksik katılımcılar tekrar denenir. Liste oturumlar arasında saklanmaz. Süresi başkasınca kapatılan ilan akışa yüklenince sahibi adına bekleyen başvurular uzlaştırılır. 543 Flutter testi geçti (541 ilk turda, 2 hedefli doğrulamada), analiz temiz, 42 emülatör kontrolü geçti. Firestore kuralları ve web test projesine yayımlandı. index.html ve main.dart.js derlemeyle eşleşti.
- `272f391` topluluk keşfi ve iki yönlü değerlendirme geçmişi için 50 kayıtlık canlı sayfalar ekledi. `lib/core/live_pages.dart` ve `firestore_paging.dart` tarih ve belge kimliğini birlikte kullanır. Üyelikler ayrı sorgulanır. Eksik sayılar alt sınır olarak gösterilir. İlan sahibinin başarılı süre sonu kontrolleri hesap ve ilan dönemine göre UTC gün sonuna dek cihazda tutulur (en fazla 256 kayıt). Görünür bekleyen başvuru varsa kontrol yinelenir. Test projesinde iki değerlendirme dizini ve web yayımlandı. 550 Flutter testi geçti (545 ilk tur, kalan 5 hedefli kontrollerde). Analiz temiz. index.html ve main.dart.js derlemeyle eşleşti.
- `48d2f2a` çevrimdışı açılışta dört dilli yeniden deneme, bağlantı dönünce devam ve yalnızca izinli statik yolları tutan önbellek ekledi. Yerel Chrome’da dokuz kontrol ve davet testi geçti. Normal web derlemesi test sitesinde index.html, main.dart.js, landing.html ve sw.js ile eşleşti. Bu paket Dart değiştirmedi. Test yükleyicisi ilk kareyi simüle eder. İlk çevrimdışı ziyaret ve çevrimdışı veri erişimi desteklenmez.
- `4096299` hesap engellerini sekmelerde canlı izler. Açık ilan ve sohbet engelleyen hesapta gizlenir. Engel kalkınca sohbet taslağı korunur. Klavye odağı ve Ctrl/Cmd+Enter eklendi. 565 farklı Flutter testi geçti (562 ilk tur, hata veren 3 test ve ek gönderim kontrolü hedefli turda). Analiz temiz, 14 yerel Chrome kontrolü geçti. Test sitesindeki index.html ve main.dart.js derlemeyle eşleşti. Engellerin gerçek hesapta çevrimdışı eşitlenmesi ve macOS Cmd kısayolu fiziksel cihazda doğrulanmadı.
- `e589262` moderasyon ekranından isteğe bağlı açılan pilot raporu ve geri bildirimde aşama seçimi ekledi. Analiz temiz, 562 Flutter testi (558 toplu, 4 hedefli) ve 52 emülatör kontrolü geçti. Test sitesindeki index.html ve main.dart.js derlemeyle eşleşti. [Raporun kapsamı ve arka plan seçenekleri](docs/PILOT_OPERATIONS.md) kayıtlı. Canlı moderatör hesabı ve gerçek Formspree gönderimi kullanılmadı.
- `e2a8af6` davetteki dili ilk açılışta önseçer. Mevcut dil ve sistem dili seçimini korur. Davet ekranı koyu görünümü, klavye odağını ve kurulum yardımına odaklanmayı destekler. Analiz temiz, 557 Flutter testi, node test/invite_landing.cjs ve 13 Chrome kontrolü geçti. Test sitesindeki landing.html, index.html ve main.dart.js derlemeyle eşleşti.
- `6fbde36` son kontenjan yarışında web hata aktarımını, dar ekranda şehir etiketini ve doğrulama düğmelerini düzeltti. [Yerel web pilotu](docs/WEB_PILOT.md) 4 Chrome profiliyle 13 kontrolü geçti. Analiz temiz, 556 Flutter testi geçti. Normal web derlemesi test sitesinde doğrulandı. Pilot köprüsünü içeren build/pilot dizinini yayımlama.
- `3026a50` kayıtlı aramalarda üyelik ve sayfa kapsamı denetimi, eski bildirimlerden güvenli dönüş, aynı ekranda sonraki eşleşmelere geçiş ve sekmeler arasında geri gitmeyen son kontrol kaydı ekledi. Analiz temiz. 556 Flutter testi (554 ilk turda, 2 hedefli testte) ve 46 yerel emülatör kontrolü geçti. Test sitesindeki index.html ve main.dart.js derlemeyle eşleşti.

## Bilinen sınırlar ve önerilen sıradaki paket

- Topluluk ve değerlendirme filtreleri yüklenen kayıtları kapsıyor. Tüm değerlendirmeler yüklenene kadar ortalama ve dağılım gizlenir. Canlı sayfaların gerçek okuma maliyeti ölçülmedi. İlan önerileri yüklenen kayıtlarla sınırlı. Şehir eşleşmesi grup yöneticisinin yazdığı bölge etiketine dayanıyor. Bunları eksiksiz toplam veya GPS ile doğrulanmış yakınlık gibi sunma.
- Takip, 20 kayıtlı arama sınırına dahil. Eşleşmeler uygulama açıldığında yüklenen ilanlar üzerinden kontrol ediliyor. Bir turda arama başına en fazla beş aday işlenir. Devam düğmesi yeni turu başlatır. Arka plan bildirimi yok. İki gerçek hesapla uçtan uca doğrulama yapılmadı.
- Kayıtlı aramalar için herkese açık ve eski tip ilan sorgularının son kontrole kadar yüklenmesi gerekir. Ana akıştaki düğme her basışta bir sonraki sayfayı yükler. Genel aramalarda üye olunan gruplar da doğrulanır. Yerel konu takipleri yalnızca herkese açık ilanları kapsar. Chrome ve emülatörle çevrimdışı kalıp yeniden bağlanma, üyelik kaybı ve eski özel ilan bağlantısı doğrulandı.
- Tekil kayda erişim için sunucu bağlantısı gerekiyor. Eski bildirimde kimlik türetmek için gereken bilgi yoksa ilgili kayıt belirlenemeyebilir. Gerçek hesaplarla yetki değişimi ve çevrimdışı dönüş senaryosu doğrulanmadı.
- İlanlarım’daki genel sayılar yüklenen sayfalara bağlı. İlan bazında inceleme ve gerekli toplu işlemler ise seçilen ilanın tüm başvurularını okur. İnceleme altışar kart gösterir. Bildirim teslimi garanti edilmez. İşlem özetleri yalnızca kaydedilen durum değişikliklerini sayar. İki hesapla canlı eşzamanlı seçim denenmedi.
- Süre sonu işlemleri hâlâ istemciye bağlı. İki sekme senaryosu demo deposunda sınandı. Canlı iki hesapla ve ağ kesintisinde doğrulanmadı.
- [Web yol haritası](PRODUCT_ROADMAP.md) mevcut özellikleri, pilot paketlerini ve bitiş ölçütlerini içerir. 4. pakette gerçek test hesaplarıyla arayüz doğrulaması açık. Sıradaki çalışma 9. pakette pilot geri bildiriminin kaybolmaması ve teslim durumunun anlaşılması. Gerçek geri bildirim gönderme, sahte istemci kullan. Moderatörün tüm başvuruları veya özel ilanları sorgulama yetkisi yok. Rapor yalnızca açıkça herkese açık ilanları içerir. Her paket sonunda iki belgeyi birlikte güncelle.

## Kota ve teslim düzeni

1. Kısa çıktı al. Önce `git status -sb`, `git log -3 --oneline` ve hedefli `rg` kullan. Tüm geçmişi, büyük dosyaları ve uzun günlükleri yeniden okuma.
2. İlişkili işleri tek pakette topla. Her küçük değişiklikte test çalıştırma. Büyük paket sonunda değişen dosyaları biçimlendir, analiz et, toplu testleri çalıştır. Hata olursa önce yalnızca ilgili testleri tekrarla. Görsel kaliteyi koru.
3. Yerelleştirme değiştiyse `flutter gen-l10n` çalıştır. Bağımlılıklar hazırsa `flutter test --no-pub -r expanded` ve `flutter build web --release --no-pub --no-wasm-dry-run` kullan. Yeni ortamda gerekirse önce `flutter pub get`. Günlükleri dosyaya yönlendirip yalnızca hata ve sonuçları incele.
4. İlgili kurallar değişirse yerel test için Java ile `firebase emulators:exec --project demo-elver --only auth,firestore "node scripts/emulator_reviews.mjs"` kullan. Bu betik bildirim, değerlendirme, kayıtlı arama ve ilan sahibi başvuru işlemlerini kapsar. İlgisiz kural değişikliklerini yayımlama.
5. `git diff --check` ve dosya listesini kontrol et. Yalnızca pakete ait değişiklikleri commit et, geliştirme dalına gönder. Web paketi için `firebase deploy --only hosting:elver-codex --project elver-codex` kullan. Yayımlanan sürümü doğrula. Yalnızca belge değiştiğinde web derleme ve dağıtım gerekmez.
6. Kullanıcıya kısa bir sonuç, test durumu, varsa sınırlamalar ve test bağlantısını ver. Kota yüzdesi veya kalan süre hakkında tahminde bulunma.
