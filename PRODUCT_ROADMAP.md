# Elver web yol haritası

Başlangıç sürümü `d06b4e4`. Hedef Eindhoven ve çevresindeki ilk kullanıcıların ilanı bulup yardımlaşmayı güvenle tamamlayabilmesi. Paketler öncelik sırasındadır. İlk üçü geliştirme, dördüncüsü pilot öncesi doğrulama ve düzeltme içerir.

## Mevcut kapsam

| Alan | Korunacak işlevler | Örnek Git kayıtları |
|---|---|---|
| Keşif | Masaüstü akış, harita, etkinlik filtreleri, takvime aktarma, topluluk ve konu keşfi | `477efe1`, `1e7653b`, `b9802ab`, `7396d1b` |
| İlanlar | Önizleme, başvuru notu, bekleme listesi, toplu işlemler, bağımsız kopya ve otomatik yenileme | `3ba9817`, `d9d52f2`, `d06b4e4` |
| İletişim | Sohbet arama, buluşma önerisi, arşiv, yeniden sohbet onayı, bildirim filtreleri ve yönlendirme | `cfa4b2f`, `8b2a3f4`, `99d39cf`, `a2e69aa` |
| Profil ve takip | Karşılıklı değerlendirme, alınan ve verilen puanlar, şehir ve konu takibi, kayıtlı arama kontrolü | `e21c39b`, `352811e`, `3c5a59b` |

Bu işlevleri yeniden planlamadan önce ilgili davranışı kodda ve testlerde kontrol et. Mevcut kapsamın tamamı iki gerçek hesapla doğrulanmış değil.

## 1. İptal, süre sonu ve bağlantı geçmişi — Tamamlandı (`ef19ea2`)

Yeni iptaller ayrı kaydedilir. Eski kapalı ilanlar geriye dönük yorumlanmaz. Katılımcı bildirimi kaydedilemezse sonuç mesajından yalnızca eksik alıcılar yeniden denenebilir. Bu liste sayfa yenilenince korunmaz. İlan sahibi geri döndüğünde akışa yüklenmiş, süresi dolmuş ilanların tüm başvuruları denetlenir. 105 başvurulu dönüş, dört dilde 350 piksel grup arşivi ve kısmi hata senaryoları geçti. Canlı iki hesap kontrolü 4. pakette.

- [x] İptal, başvuru sonuçlandırma ve bildirim kaydının sonuçlarını ayır. Yalnızca eksik işlemleri yeniden dene. Başarıyla kaydedilmiş bildirimi tekrar okunmamış yapma.
- [x] Süreyi başka bir kullanıcı kapattığında ilan sahibi geri dönünce açık başvuruları güncel durumlarına göre sonuçlandır. Seçilen kişileri otomatik olarak tamamlanmış sayma.
- [x] Bağlantılar, sohbet ve bildirimlerde iptal, süre sonu ve başarıyla tamamlanma durumlarını tutarlı göster. Arşiv izinlerini ve karşılıklı onayı koru.

**Bitiş ölçütü** — Grup iptali sırasında bir alıcının bildirimi kaydedilemezse yeniden deneme diğerlerini etkilemez. Başka kullanıcının süresini kapattığı ilanda ikinci sayfadaki bekleyen başvuru da sonuçlanır. Eski sohbet yeni ilana taşınmaz.

Başlangıç noktaları · `my_requests_screen.dart`, `home_screen.dart`, `owner_actions.dart`, `notification_repository_impl.dart`.

## 2. Eksiksiz listeler, doğru sayılar ve okuma maliyeti — Tamamlandı (`272f391`)

- [x] Topluluk keşfinde ve alınan/verilen değerlendirmelerde 200 kaydın ötesine sayfalı erişim sağla. Filtre, sıralama ve erişim izinlerini sayfalar arasında koru.
- [x] İlanlarım ve profil özetlerinde gerçek toplam ile yüklenmiş kayıt sayısını ayır. Eksik veriden kesin toplam veya ortalama gösterme.
- [x] Eski sayfa yüklenemezse görünür sonuçları koru. Yeniden denemede aynı sayfayı çoğaltma. İlk açılış ve sonraki sayfa için okuma sayılarını karşılaştır.

**Bitiş ölçütü** — Yerel test verisinde 201. kayıt bulunur. Aynı tarihli kayıtlar, filtre değişimi ve ağ hatası altında atlama veya tekrar oluşmaz. İlk açılışta tüm geçmiş indirilmez.

Başlangıç noktaları · `community_repository.dart`, `rating_repository_impl.dart`, `demo_repositories.dart`, `my_requests_screen.dart`.

**Doğrulama** — Sabit sıralı 201 kayıtla testte ilk istek 50, kalan dört istek 50, 50, 50 ve 1 kayıt döndürdü. Başarısız sayfa tekrarında ilk sayfa yeniden istenmedi. Aynı tarihli 201 toplulukta filtre korundu. İlan sahibinin aynı gün ikinci başarılı kontrolde başvuru sorgusu tekrarlanmadı. Bunlar yerel test ölçümleridir. Sunucuda değişen sayfa sınırları sonraki sayfaları yeniden yükleyebilir. Gerçek Firebase fatura etkisi ölçülmedi.

## 3. Kayıtlı aramalar ve bağlantı kesintisinden dönüş — Tamamlandı (`3026a50`)

- [x] Mevcut sayfalama ve son kontrol mantığını herkese açık, eski tip ve üyelere özel ilanlarda sınayıp eksik kalan aralıkları gider. Üyelik kaybında erişimi yeniden denetle.
- [x] Bir aramada beşten fazla eşleşme olduğunda kalanları sonraki kontrolde işle. Aynı ilanı birden fazla takip bulduğunda bildirim tekrarını önle.
- [x] Çevrimdışı, eksik sonuç ve gerçekten boş liste durumlarını ayır. Bağlantı dönünce yarım kalan kontrolü sürdür. Erişilemeyen eski bildirimlerden güvenli bir dönüş sun.

**Bitiş ölçütü** — Yedi eşleşme, eşit zaman damgaları, kesilen ikinci sayfa ve başarısız bildirim kaydı birlikte sınanır. Erişilebilir eşleşmeler kaybolmaz, erişimi kaldırılan özel içerik gösterilmez.

Başlangıç noktaları · `saved_search.dart`, `home_screen.dart`, `focused_pages.dart`, `notification_repository_impl.dart`.

**Doğrulama** — Aynı anda eklenmiş yedi ilanı iki takiple sınayan test, hem normal akışta hem ikinci sayfa ve bildirim hatasından sonra yedi tekil kayıt üretti. Yetki değişiminde kayıt açma ve bildirim oluşturma kontrolleri emülatörde geçti. Gerçek tarayıcı ağ kesintisi 4. pakette.

## 4. İki hesapla web pilotu ve son düzeltmeler — Yerel pilot geçti

- [ ] Test ortamında izinli iki hesapla davet, ilan, başvuru, seçim, buluşma, tamamlama, karşılıklı değerlendirme ve arşiv akışını doğrula. İptal ve süre sonu yollarını ayrıca dene.
- [ ] İki ayrı tarayıcı oturumunda ağ kesintisi, üyelik kaybı ve engelleme sonrasında eski bağlantıları kontrol et. Son kontenjan için iki aday ve bir ilan sahibi gerektiren yarışı emülatörde üç kimlikle sına.
- [ ] 350–390 piksel mobil web ve masaüstünde dört dil, koyu tema, büyük yazı ve klavye kullanımını kritik ekranlarda denetle. Tespit edilen sorunları aynı pakette düzelt.
- [x] Sonuçları sürüm ve ortam bilgisiyle kaydet. Hesap erişimi nedeniyle çalıştırılamayan senaryoları açık bırak.

**Bitiş ölçütü** — Kritik akışlar gerçek tarayıcıda doğrulanır. Yetkisiz görünürlük, veri kaybı, çift seçim veya akışı durduran ekran hatası kalmaz. Pilot için açık riskler yayımdan önce listelenir.

**6fbde36** — [Yerel Chrome pilotu](docs/WEB_PILOT.md) ve 556 Flutter testi geçti. Emülatörde üç kimlikle son yer yarışı, çevrimdışı üyelik kaybı ve eski ilan bağlantısı, engellenen gönderen, iptal ve süre sonu doğrulandı. Davet ve ana sayfa EN 1340, TR 390, DE 350 koyu, NL 375 koyu %135 yazıyla kontrol edildi. Test sitesindeki index.html ve main.dart.js derlemeyle eşleşti. İzinli iki hesapla canlı akış, engelleme sonrası eski bağlantılar ve tüm kritik ekranlarda klavye denetimi açık.

## 5. Davet ve ilk ziyaret deneyimi

- [x] Dil seçimini davetten uygulamaya kadar koru. Kayıtlı tercihleri ve ilan, topluluk, kod, kampanya ve rehber bağlantılarını gözet.
- [x] Dil değişiminde klavye odağı, erişilebilir adlar, mobil düzen ve koyu görünümü dört dilde denetle. Davet bağlantısı testlerini genişlet.

**e2a8af6** — Dört dilde, tarayıcı dilinden farklı bir seçimle davet geçişi ve klavye odağı doğrulandı. İlk açılışta dil önizlenir ve kullanıcı onaylayabilir. Kayıtlı tercih korunur. Statik QR genel davet içindir, özel ilan ve grup bağlantılarını taşımaz.

## 6. Pilotun izlenmesi ve geri bildirim — Tamamlandı

- [x] Mevcut pilot ölçümlerini ve geri bildirim akışını incele. İlk ilan, ilk yanıt ve tamamlamada hangi bilgiler eksik kalıyor belirle. Eksik veriyle yanıltıcı oran gösterme.
- [x] İzin veya maliyet gerektirmeyen iyileştirmeleri uygula. Uygulama kapalıyken bildirim ve süre sonu seçeneklerini karar için ayrı belgeye al.

**e589262** — [Pilot raporu ve karar belgesi](docs/PILOT_OPERATIONS.md). Mevcut kurallar doğrultusunda herkese açık ilanlar, farklı ilan sahipleri ve tamamlanan ilanlar gösterilir. Canlı veride özel başvurular okunmaz. Geri bildirim aşaması isteğe bağlıdır. Dört dilde 350 piksel genişlikte hata ve tekrar deneme kontrolleri geçti. Canlı hesap ve dış gönderim denenmedi.

## 7. Pilotun açık kalan erişim senaryoları — Yerel kapsam tamamlandı

- [x] Engelleme sonrası eski ilan bağlantısı, bildirim ve açık sohbet davranışını iki yönde incele. Mevcut görünürlük kurallarını koruyarak izin verilmeyen işlemlere götüren yolları düzelt. Chrome pilotuna engelleme ve engeli kaldırma kontrolleri ekle.
- [x] Kritik pilot adımlarında klavye ve odak denetimini genişlet. Yeni kullanıcı, ilan oluşturma, mesaj ve arşiv akışında önce mevcut testleri kontrol et. Dar ekran, büyük yazı ve koyu görünümde sorunları aynı pakette gider.
- [x] İzinli hesap olmadan yapılabilen kontrolleri emülatörde tamamla. Gerçek e-posta doğrulaması ve iki izinli hesapla canlı kullanıcı denemesi ayrı kalır.

**4096299** — [Yerel pilot](docs/WEB_PILOT.md) 14 Chrome kontrolüyle geçti. İki sekmede aynı hesap, iki yönde engel ve kaldırma, eski ilan ve bildirim hedefleri, mesaj reddi, taslağı kaybetmeden dönüş sınandı. 350 piksel genişlikte klavyeyle dil seçimi ve arşivden vazgeçme, 390 pikselde ilan önizlemesinden dönüş doğrulandı. Test sitesinde izinli hesaplarla e-posta doğrulaması ve tam kullanıcı akışı açık.

## 8. Çevrimdışı web açılışı ve davet gizliliği — Tamamlandı

- [x] web/sw.js ve web/index.html içinde bağlantı kesildiğinde uygulama açılışını incele. Mevcut ağ önceliğini koru. Yükleyici takılı kaldığında dört dilde, erişilebilir yeniden deneme ve bağlantı geri gelince devam yolu sun.
- [x] Servis çalışanının gezinme isteklerini sorgu parametreleriyle önbelleğe almasını önle. Davet kodlarını ve özel bağlantıları kayıtlı anahtarlarda bırakma. Güncellemede yalnızca Elver’in eski kabuk önbelleğini temizle.
- [x] Yerel Chrome’da servis çalışanı açıkken çevrimdışı yeniden yükleme, davet parametrelerinin korunması, bağlantının geri gelmesi ve önbellek kapsamını denetle. Mevcut veri erişim sınırları devam eder.

**48d2f2a** — Dokuz yerel Chrome kontrolü ve davet testi geçti. Ağ kesintisi, eski kabuk önbelleği, kodlu davet, yeniden bağlanma ve takılan açılış sınandı. [Kapsam ve sınırlar](docs/WEB_PILOT.md) kayıtlı. Test sitesinde dört dosya doğrulandı.

## 9. Pilot geri bildiriminin korunması — Sıradaki

- [ ] Mevcut form ve göndericiyi incele. Kullanıcı metnini yanlışlıkla geri gidince kaybetmemeli. İletişim bilgilerini cihazda kalıcı tutma.
- [ ] Yinelenen gönderimi önle. Bağlantı hatası, gönderim sınırı ve başarı durumlarını ayır. Manuel kopyalama ve tekrar denemede aşama seçimini koru. Yeni dış hizmet ekleme.
- [ ] Dört dilde, dar ekranda ve klavyeyle kontrol et. Teslim senaryolarını yalnızca sahte istemci ile doğrula.

## Ayrı karar gerektiren işler

- Web push ve uygulama kapalıyken zamanlanmış işlemler için izin, altyapı ve maliyet kararı gerekiyor. Mevcut takip ve süre kontrolleri uygulama çalışırken devreye giriyor.
- Android, gelir modeli ve üretim ortamına geçiş bu planın dışında. Orijinal uygulama korunur.

## Güncelleme düzeni

Her paket sonunda [devir dosyasındaki](PROJECT_HANDOVER.md) toplu doğrulama adımlarını uygula. Bu listede yalnızca doğrulanan maddeleri işaretle, ilgili sürümü ve kalan sınırlamayı yaz. Görsel kaliteyi her pakette kontrol et. Yalnızca belge değiştiğinde web derlemesi ve dağıtım yapma.
