# RunScape AR — MVP

Tarih: 31 Ekim 2026.

## Ürün hedefi

Kullanıcı kendi outdoor aktivitesini veya kayıtlı rotasını seçip 3D olarak inceleyebilir; uygun cihaz ve kamera izniyle gerçek bir yüzeye AR olarak yerleştirebilir.

Mevcut outdoor tasarımı tüm MVP ekranlarında ortak renk, tipografi, kart, buton ve durum bileşenleriyle uygulanır. Arayüzün mevcut dili İngilizcedir.

## Kapsam

- İki adımlı onboarding; tamamlanma cihazda saklanır.
- Bir kez gösterilen veri kaynağı seçimi; Apple Fitness ve Strava isteğe bağlıdır.
- Health erişimi yalnızca kullanıcının kaynak bağlama eylemiyle istenir. Kamera izni yalnızca AR açıldığında istenir.
- Ortak Strava bağlantı ekranı; yükleme, hata, iptal ve başarı sonrası geri dönüş.
- Apple Fitness outdoor aktiviteleri ve Strava'nın son 90 aktivitesi; Strava kayıtlı rotaları için sayfalama.
- Arama, sıralama, yenileme, boş/hata/yükleme durumları ve veri kaynaklarına ulaşma.
- Aktivite/rota detayı, gerçek GPS verisiyle 3D önizleme, yükseklik profili, metrikler ve doğru veri kaynağı etiketi.
- AR yerleştirme, ölçekleme, yeniden konumlandırma; desteklenmeyen cihaz ve reddedilmiş kamera izni için açıklama.
- Veri kaynağı ayarları, Strava bağlantısını kesme, Health izinlerini yönetme ve kütüphaneye geri dönüşte yenileme.
- Açık/koyu görünüm, Dynamic Type, erişilebilirlik etiketleri ve Reduce Motion desteği.

## Ana akış

1. İlk açılış → onboarding.
2. Tanıtımı bitir/atla → veri kaynağı seçimi.
3. Kaynak bağla veya daha sonra bağlamak üzere devam et → kütüphane.
4. Aktivite/rota seç → detay ve 3D önizleme.
5. AR aç → gerekirse kamera izni → masayı tara → üç noktayla alanı işaretle → alanı onayla → sığdırılmış rotayı yerleştir.
6. Geri dön → kütüphane. Ayarlardan kaynakları yönet.

`hasCompletedOnboarding` ve `hasCompletedSourceSetup` ayrı saklanır. Kaynak seçimini tamamlayan kullanıcı sonraki açılışta kütüphaneye gider. Strava bağlantısı kesilse bile onboarding tekrarlanmaz.

## Bu MVP'ye eklenmeyen işler

Harita üzerinde rota düzenleme, aktivite replay, sosyal akış, paylaşım/export, abonelik, hesap oluşturma ve çevrimdışı senkronizasyon bu kapsamda uygulanmaz. RunScape kendi parola hesabını oluşturmaz; kullanıcı verileri Apple Health ve isteğe bağlı Strava'dan okunur.

## Doğrulama ve yayın sınırı

Kod ve derleme doğrulaması, gerçek cihazla uçtan uca testin yerini tutmaz. MVP'nin kullanıcıya dağıtılmaya hazır sayılması için şu doğrulamalar halen gereklidir:

- Gerçek Strava hesabıyla izin, token değişimi, uygulamayı yeniden açma ve bağlantı kesme.
- Apple Health izin verildiğinde/reddedildiğinde, GPS verisi olan/olmayan aktiviteyle cihaz testi.
- Gerçek iPhone üzerinde kamera reddi, AR yerleştirme ve arka plan/ön plan davranışı.
- Küçük ekran, büyük metin ve VoiceOver ile tüm bağlantı akışlarının kontrolü.
- Mac üzerindeki yerel broker yerine cihazın erişebildiği kalıcı HTTPS broker, geçerli sunucu yapılandırması ve dağıtım imzalama ayarları.

Bu çalışma App Store yayını veya sunucu dağıtımı yapmaz. Yerel broker erişimi, Strava'nın gerçek yetkilendirme işleminin tamamlandığını kanıtlamaz.

## Bu turdaki kontrol sonuçları

- Debug ve Release iOS Simulator hedef derlemeleri başarılı.
- Kütüphane bağlantı geçişi/iptal testleri: 3 test tanımı, 4 senaryo başarılı.
- SwiftLint strict: 117 dosyada 0 ihlal.
- SwiftFormat: 117 dosyada biçimlendirme değişikliği gerekmiyor.
- `git diff --check` başarılı.
- Xcode, CoreSimulator servisinin SDK'ya göre eski olduğunu bildiriyor. Bu turda yeni ekranların simülatörde etkileşimli testi yapılmadı; derleme başarısı çalışma testi olarak değerlendirilmez.

## Son doğrulama — 31 Ekim 2026

- XCTest UI hedefi ve `Scripts/test-ui.sh` eklendi. İlk çalıştırmadaki test başlangıcı hatası düzeltildikten sonra 5/5 ekran testi geçti: onboarding → kaynak seçimi → kütüphane → ayarlar, onboarding atlama, geri dönen kullanıcı, giriş yapılandırma hatası ve tanıtıma geri dönüş, kütüphane araması.
- Root SwiftPM kontrolleri 9 test tanımıyla başarılı: bağlantı geçişleri/iptal, aktivite kaynak ve geometri eşlemesi, çevrimdışı detay hatası, Health izni istemeden durum okuma, tekrar izin istememe ve hata sonrası yeniden deneme.
- Domain: 14 başarılı; DataLayer: 27 başarılı ve 6 canlı entegrasyon testi atlandı; Platform: 37 başarılı.
- Broker: 6 başarılı test; token/refresh istekleri gerçek ağ yerine sahte upstream ile doğrulandı. Node gereksinimi `.env` yükleme desteği için 22+ olarak güncellendi.
- İmzalı fiziksel iPhone uygulaması ve Release Simulator derlemesi başarılı. Minimum uygulama hedefi belgelenen iOS 17 ile eşlendi; kamera izin açıklaması tamamlandı.
- SceneKit delegate geri çağrıları, koordinatörün MainActor durumunu ana kuyrukta günceller.
- SwiftFormat ve SwiftLint strict: 120 dosyada temiz; `git diff --check` başarılı.
- Testler CI'a bağlandı; XCTest sonuçları `TestResults/` altında tutulur ve CI artifact'i olarak saklanır.
- Başarılı UI turunun kaynak seçimi ve yükleme ekranı görüntüleri `Screenshots/OutdoorUI/mvp-sources.png` ve `mvp-library-loading.png` altında.

### Tamamlanamayan cihaz doğrulamaları

İmzalı uygulama eşlenmiş iPhone'a veriler silinmeden yüklendi. Fiziksel cihazın UI test koşucusu `Authentication canceled` ile durdu; bu bir başarılı cihaz testi sayılmaz. Gerçek Strava hesabıyla kullanıcı yetkilendirmesi, Health veri paylaşımı ve gerçek yüzeyde AR yerleştirmesi için cihaz sahibinin etkileşimi gerekir.

Health kaynağını atlayan kullanıcı için izin istenmeden workout sorgusu yapılmaması ayrıca eklendi ve birim testi geçti. Bu son değişiklikten sonra boş kütüphane ekranını tekrar doğrulama girişiminde simülatörün test servisi `Mach error -308 / server died` ve runtime için `Malformed bundle does not contain an identifier` hatası verdi. Son ekranda boş durumun görünmesini bekleyen sıkılaştırılmış test bu yüzden tamamlanamadı. Önceki 5 ekran testinin başarısı korunur; bu son çalışma bir başarı olarak sayılmaz.

Gerçek Strava onayı, kullanıcı Health verileri, fiziksel AR ve kalıcı HTTPS broker dağıtımı henüz uçtan uca doğrulanmadı. Uygulama kodunun ve yerel testlerin tamamlanması App Store yayınının tamamlandığı anlamına gelmez.

Son imzalı derleme (Health izin sorgusu düzeltmesi dahil) eşlenmiş iPhone'a yeniden yüklendi ve `devicectl` normal uygulama açılışını başarılı olarak bildirdi. Son Release Simulator hedef derlemesi, 9 view-model testi, broker testleri, 120 dosyanın format/lint kontrolleri ve diff kontrolü tekrar başarılı oldu. Cihazdaki gerçek hesap/Health/AR etkileşimleri için yukarıdaki kullanıcı doğrulaması gereksinimi devam eder.


## Masa alanına göre AR yerleştirme — 31 Ekim 2026

Önceki otomatik yerleştirme kaldırıldı. Kamera açıldığında rota görünmez. ARKit'in algıladığı yatay yüzey çerçevesi gösterilir; kullanıcı masa üzerindeki ilk köşeyi, aynı kenarın sonraki köşesini ve karşı kenarı işaretler. Dördüncü köşe otomatik tamamlanır. Alan en az 20 cm kenarlara sahip olmalı ve tüm köşeleri aynı algılanan yüzeyin gerçek poligonu içinde kalmalıdır. Algılanmış zemin/tavan sınıfları seçimden çıkarılır; sınıflandırma bulunmayan cihazlarda masayı kullanıcı seçer.

Alan ölçüsü santimetre cinsinden gösterilir. Kullanıcı “Place route inside area” ile onaylayana kadar rota yerleştirilmez. Çizgi kalınlığı dahil gerçek SceneKit bounds'u ölçülür, alan merkezine oturtulur ve kenarlarda %12,5 boşluk bırakacak tek bir ölçek uygulanır. Dikey boyut ayrıca en fazla 35 cm ve alanın kısa kenarının %75'i ile sınırlandırılır. Pinch ile rota küçültülebilir veya ilk sığdırılmış boyutuna geri büyütülebilir; bu boyutu aşamaz.

“Undo point” son noktayı geri alır; “Start again”/“Measure a new area” masa ölçümünü sıfırlar. Yüzey kaybolur, değişir veya takip zayıflarsa yerleştirme durdurulur. Gerçek masa sınırının doğruluğu ARKit'in tahminine ve kullanıcının alan seçimine bağlıdır; otomatik semantik masa tanıma iddiası yoktur.

Doğrulama: Platform paketinde 47 test başarılı. Bunlar döndürülmüş alanları, iki taraflı derinlik seçimini, dejenere ölçümleri, sınır yönünü, algılanan poligon dışına taşan dördüncü köşeyi, bbox yerine gerçek poligon kontrolünü, yükseklik sınırını ve gerçek SceneKit geometrisinin kalınlığıyla sığdırılmasını kapsar. iPhone hedef derlemesi ve lint/format kontrolleri başarılı. Fiziksel masa üzerinde üç noktalı ölçüm ve yerleştirme henüz kullanıcıyla doğrulanmadı.

Yeni masa ölçümü sürümünün fiziksel iPhone'a yükleme denemesi, cihaz kilitli olduğu için `device was still locked / device has not been unlocked recently` yanıtıyla reddedildi. Önceden yüklü MVP sürümü bu yeni masa ölçümü akışını içermez; bu değişiklik için cihazın kilidi açıldıktan sonra yeniden yükleme gerekir.

Cihaz sahibi kilidi açtıktan sonra yeni masa ölçümü sürümü fiziksel iPhone'a başarıyla yüklendi. Önceki kilit nedeniyle yükleme engeli giderildi. Masa alanını işaretleme ve gerçek yüzeye yerleştirme için fiziksel kullanım doğrulaması devam eder.


## Yüzey bulunamaması düzeltmesi — 31 Ekim 2026

Cihaz geri bildiriminde yüzey algılama aşamasında kalındı. İncelemede zemin sınıfının özellikle reddedildiği ve ilk nokta için tamamlanmış `existingPlaneGeometry` sınırının zorunlu olduğu bulundu. Bu iki kısıt kaldırıldı.

İlk nokta, kamera altındaki 15 cm–3 m mesafedeki tahmini yatay yüzeyden seçilebilir; tamamlanmış mesh veya bir ARPlaneAnchor zorunlu değildir. Zemin ve masa geçerlidir; kamera üstündeki yüzeyler reddedilir. İlk nokta, bağımsız bir ölçüm anchor'ıyla yüzey düzlemini sabitler. Sonraki noktalar bu düzlemle ekran ışınının kesişiminden hesaplanır; ARKit'in küçük veya değişen poligon sınırına ve plane ID'sine bağlı değildir.

Bu manuel ölçüm yolunda alanın tüm köşeleri, kullanıcı tarafından fiziksel düz yüzey üzerinde kontrol edilir. Önceki otomatik polygon-içerme koşulu artık bu manuel akışın yerleştirme önkoşulu değildir. Rota hâlâ onaylanan dikdörtgenin içine kenar boşluğu ve yükseklik sınırıyla sığdırılır; kendiliğinden yerleştirilmez.

Coaching katmanı, tamamlanmış bir plane oluşmasını beklemek yerine kullanılabilir ilk yüzey bulunduğunda kapanır. İlk nokta olmadan yüzey uydurulmaz. Takip için yeterli görsel detay yoksa aydınlatma, dokulu bir kenarı kadraja alma ve yavaş hareket etme yönlendirmesi gösterilir.

Doğrulama: Platform'da 53 test başarılı; yeni testler zeminin/masanın kabulünü, tavan ve uzak noktaların reddini, mesh olmadan noktaların projeksiyonunu, yönü değişen anchor'ı, paralel/geriye giden ışınları ve geçersiz takip değerlerini kapsar. İmzalı iPhone ve Release derlemeleri başarılı; format/lint temiz. Fiziksel yüzey algılama başarısı yeni sürümde cihaz kullanımıyla ayrıca doğrulanmalıdır.


## Coğrafi harita — 31 Ekim 2026

Detay ekranında Apple MapKit haritası, gerçek GPS izi, başlangıç/bitiş işaretleri, yol/uydu seçimi ve tüm rotaya dönme kontrolü eklendi. Kullanıcının mevcut konumu sorgulanmaz; harita rota koordinatlarından açılır.

AR açılırken kuzey yukarı uydu haritası hazırlanır. Harita tabanı, zemin üzerindeki rota izi ve yüksekliği üç kat vurgulanan rota birlikte aynı SceneKit kökünde ölçülüp işaretlenen alana sığdırılır. Rota noktaları snapshot'ın `point(for:)` dönüşümünden alınır; böylece harita ile rota aynı koordinatları paylaşır. Haritanın üst kenarı kuzeyi gösterir; fiziksel pusula yönüne otomatik hizalanmaz. Bu düz bir coğrafi tabandır; rota dışındaki arazinin 3D yükseklik modeli değildir.

Harita için ağ gerekir. Hazırlama 25 saniyede zaman aşımına uğrar; hata halinde yeniden deneme ve yalnızca rotayla devam etme vardır. Kullanıcı yükleme sürerken de yalnızca rotayı seçebilir. Harita verisinin Apple atfı korunur. Koordinat sınırı kare, kenar boşluklu ve tarih çizgisi geçişlerine uygundur; hatalı koordinatlar elenir.

Doğrulama: imzalı iPhone derlemesi başarılı, Platform paketinde 57 test geçti, SwiftLint strict önbelleksiz 130 dosyada temiz. Yeni testler kuzey/doğu yönünü, harita kenar boşluğunu, aynı koordinatların minimum boyutunu, geçersiz koordinatları ve tarih çizgisi geçişini kapsar. Telefon kilitli olduğundan bu aşamadaki yükleme denemesi başarısız; yeni harita ekranlarının cihaz üzerinde görsel doğrulaması henüz yapılmadı. Önceki yüzey ölçümünün çalıştığı kullanıcı tarafından doğrulandı.

Canlı Apple MapKit uydu snapshot'ı macOS üzerinden ayrıca yüklendi ve 1024×1024 görüntü görsel olarak incelendi. Örnek GPS noktalarının görüntü sınırları ve doğu yönü doğrulandı. AppKit ve UIKit'in düşey görüntü koordinat yönleri farklıdır; iOS sahnesi doğrudan UIKit snapshot koordinatlarını kullanır. Bu kontrol, iPhone ekran/AR testinin yerini tutmaz.

Kullanıcı telefonu açtıktan sonra haritalı sürüm eşlenmiş iPhone'a başarıyla yüklendi ve normal uygulama açılışı devicectl tarafından doğrulandı. Yeni haritaların fiziksel cihazda görsel/AR doğrulaması için kullanıcı etkileşimi devam eder.

Simülatör tekrar açılabildi. Harita türünü değiştirme ve tüm rotaya dönme ekran testinde, harita etiketinin overlay düğmesinin erişilebilirliğini kapsadığı bulundu. Etiket harita katmanına taşındı; tekrar çalıştırılan test geçti (1/1). Ekran görüntüsü `Screenshots/OutdoorUI/geographic-route-detail.png`, sonuç `/tmp/runscapear-map-ui-v2.xcresult` altında. Debug Simulator ve fiziksel iPhone derlemeleri başarılı. Son erişilebilirlik düzeltmesi yeniden derlendi; cihaz otomatik kilitlendiğinden bu küçük son değişikliğin yüklemesi henüz tamamlanmadı, ana haritalı sürüm telefonda yüklü.


## Gerçek 3D arazi — 31 Ekim 2026

Düz harita tabanı, gerçek yükseklik modelinden üretilen 65×65 örnekli üçgen arazi ağıyla değiştirildi. Mapzen/AWS Terrarium yükseklik kareleri anahtarsız HTTPS üzerinden alınır, metreye çözülür ve rotanın Web Mercator alanından örneklenir. Kaynak: https://registry.opendata.aws/terrain-tiles/ ; kodlama ve atıflar: https://github.com/tilezen/joerd/tree/master/docs . Örnekleme zoom'u sınırlıdır, görüntülenen alan genellikle en fazla dört kare kullanır; HTTP zaman aşımı ve sistem önbelleği vardır.

Uydu dokusu bu kabartmalı yüzeye kaplanır. Yükseklik üç kat vurgulanır ve ekranda belirtilir. Model, sınırlarında yan yüzeylerle kapanır. Rota, DEM yüzeyine oturur ve GPS örnekleri arasında sıklaştırılır; yükseklik örneklemesi ağın üçgen köşegeniyle aynı olduğundan eyer biçimli hücrelerde yüzeyin içine gömülmez. Görsel arazi yüksekliği DEM'den, aktivite metrikleri ve eğim renkleri kayıtlı GPS verisinden gelir. Bina/ağaç modelleri eklenmez; bu kaynak çıplak zemin modelidir. Gerçekte düz alanlara yapay tepe eklenmez.

Detaydaki 3D önizleme artık aynı gerçek arazi modelini gösterir; kamera döndürme, yakınlaştırma ve sıfırlama desteklenir. Normal MapKit haritası da gerçekçi yükselti ve 55° eğimli kamerayla açılır, kullanıcı kamerayı döndürebilir/eğebilir. AR aynı arazi/rota modelinin gerçek bounds'unu kullanarak mevcut üç noktalı ölçüme sığdırır. Düz uydu tabanı önceki sürümün davranışıdır; bu bölüm onun yerine geçer.

Doğrulama: canlı Alp arazi yükleme testi dahil 63 Platform testi geçti. PNG kanal/metre çözümlemesi, kuzey-güney satır yönü, üçgen örnekleme, bozuk veri ve sınırlar test edildi. Canlı test varsayılan olarak kapalıdır; `RUN_LIVE_TERRAIN_TEST=1 swift test --package-path Packages/Platform` ile açılır. iPhone ve Simulator derlemeleri, harita etkileşim ekran testi (1/1), SwiftLint strict (135 dosya) ve diff kontrolü başarılı. Gerçek dağ modeli simülatörde görsel olarak doğrulandı; `Screenshots/OutdoorUI/real-3d-terrain.png` örnek Alp verisini gösterir. Yeni 3D sürümünün fiziksel cihaza yükleme denemesi telefon kilitli olduğu için reddedildi; cihazda önceki düz tabanlı harita sürümü vardır.

Son sürümde gerçek 3D arazi önizlemesi detayın ilk görseli yapıldı; MapKit çevre haritası altında kalır. Kullanıcı telefonu açtıktan sonra gerçek 3D sürüm iPhone'a başarıyla yüklendi. Önceki düz tabanlı sürüm böylece güncellendi; fiziksel masa üzerinde son 3D modelin kullanıcı testi ayrıca gereklidir.

Son ekran sıralamasıyla harita etkileşimi testi tekrar geçti (1/1, `/tmp/runscapear-terrain-ui-final.xcresult`). Uygulamanın normal iPhone açılışı da devicectl tarafından doğrulandı.
