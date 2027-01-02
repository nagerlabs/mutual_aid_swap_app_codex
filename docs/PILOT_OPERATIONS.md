# Pilot verilerini yorumlama ve arka plan kararları

## Pilot raporu

Moderasyon ekranından pilot raporunu açınca mevcut izinlerle bir defalık sunucu sorguları çalışır. Yenile düğmesi yeni bir okuma başlatır. Moderasyon kuyruğunu açmak bu sorguları tetiklemez.

- Kullanıcı sayısı, yüklenen herkese açık profil belgelerinin sayısıdır. Kayıt kaynağı yalnızca dolu olan profillerde sayılır. Bu bilgi davet tıklamalarını ölçmez.
- İlan veren kişi sayısı, açıkça herkese açık olarak işaretlenmiş mevcut ilanlardaki farklı sahip kimliklerini sayar. İlanını silen biri görünmeyebilir. İlk ilan tarihi ve kayıtla ilk ilan arasındaki süre buradan çıkarılamaz.
- Tamamlanan ilan sayısı durumu tamamlandı olan ilanları sayar. Bir grup ilanı birden çok kişiye yardım sağlamış olabilir. Topluluğun üye sayısı topluluk belgesinden gelir. İlan sayıları yalnızca herkese açık ilanları kapsar.
- Başvuruları topluca okuma yetkisi moderatörlere verilmemiştir. Raporlara özel erişim izinleri ölçüm amacıyla kullanılmaz. Gerçek ortamda yanıta, eşleşmeye ve tamamlanan başvurulara ilişkin oranlar gösterilmez. Demo verisindeki yanıt işareti mevcut sohbet, aktif eşleşme veya tamamlanma durumudur. İlk yanıt süresi ölçülmez.
- Profil ve ilan başına ayrı ayrı 1000, topluluklar için 200 kayıt sınırı vardır. Her sorgu fazladan bir kayda bakarak kesilmeyi algılar. Sınır aşıldığında veya bekleyen yazma olduğunda kısmi sonuç uyarısı gösterilir. Ayrı sorgular eşzamanlı bir veritabanı görüntüsü sağlamaz.
- Geri bildirim formunda kullanıcı isteğe bağlı olarak ilan verme, ilk yanıt veya yardımı tamamlama aşamasını seçebilir. Seçim mevcut gönderim konusuna ve e-posta için kopyalanan metne eklenir. Hesap veya ilan kimliği otomatik eklenmez. Gerçek gönderim denemesi yapılmaz.

## Karar bekleyen seçenekler

| Seçenek | Pilot için getirisi | Karar öncesi gerekenler |
|---|---|---|
| Mevcut uygulama içi kontroller | Ek hizmet açmadan bildirim ve süre kontrolü | Kapalı uygulamada gecikme kabul edilmeli. İlk pilot için önerilen seçenek. |
| Sunucuda süre sonu kontrolü | Uygulamayı kimse açmasa da ilanları kapatma | Tarama sıklığı, okuma ve yazma bütçesi, görev yetkileri, aynı işin güvenle tekrarlanması ve geri alma planı. |
| İsteğe bağlı web bildirimi | Kapalı uygulamada kullanıcıya ulaşma | Açık tercih, izin reddi ve iptal akışları, cihaz kaydını silme, üyelik ve engelleme kontrolü, bildirim içeriğinde özel veri göstermeme. |
| Sunucu tarafında toplu pilot sayıları | Moderatörün özel kayıtlara erişmeden yanıt ve tamamlama eğilimini görmesi | Ölçüm tanımı, saklama süresi, düşük katılımlı gruplarda gizlilik, maliyet ve erişim kararı. |

Önce pilot geri bildiriminde gecikme ve kaçırılan yanıt sorunlarını ayrı değerlendir. Süre sonu gecikmesi baskınsa zamanlanmış işi, kaçırılan mesajlar baskınsa izinli bildirimleri ele al. Hiçbir seçenek için yeni hizmet, ücretli plan veya ek erişim açılmadı.
