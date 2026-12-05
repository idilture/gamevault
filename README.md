# GameVault

Steam benzeri bir dijital oyun mağazasının veritabanı katmanı. Tamamı PostgreSQL üzerinde SQL ve PL/pgSQL ile yazıldı, arayüz yok, her şey `psql` ile kullanılıyor.

Projenin asıl problemi **eşzamanlı işlemlerde paranın tutarlı kalması**:

- bir pazar ilanı en fazla bir kez satılır,
- bir kullanıcı aynı bakiyeyi iki kez harcayamaz,
- her cüzdanın bakiyesi her zaman kendi işlemlerinin toplamına eşittir ve negatif olamaz.

Bütün kurallar veritabanının içinde (constraint, trigger, fonksiyon, transaction) olduğu için sorguyu kim gönderirse göndersin geçerli.

Veritabanı Sistemleri dersi dönem projesi, İdil Türe, Arel Üniversitesi.

## Kurulum

PostgreSQL 16 veya üstü gerekiyor.

```bash
createdb -U postgres gamevault
psql -U postgres -d gamevault -f run_all.sql
```

Kurulum yaklaşık 3 dakika sürüyor. Sonunda iki defter kontrolü de `0` yazmalı. Sadece şema ve katalog için (birkaç saniye):

```bash
psql -U postgres -d gamevault -v noseed=1 -f run_all.sql
```

## Menü

```bash
psql -U postgres -d gamevault -f menu/menu.sql 2>/dev/null
```

Menü sadece psql komutlarıyla (`\prompt`, `\echo`, `\if`, `\gset`, `\ir`) yazıldı. Açılışta giriş ve kayıt ekranı var. Şifreler `pgcrypto` ile bcrypt hash'i olarak saklanıyor, menüde yazılırken ekranda görünmüyor. Giriş fonksiyonları (`login_user`, `login_publisher`, `login_admin`) yanlış kullanıcı adında da yanlış şifrede de aynı hatayı veriyor; banlı kullanıcı giriş yapamıyor. Her girdi yazıldığı anda `input_problem` fonksiyonuyla kontrol ediliyor (kullanıcı adı alınmış mı, tarih geçerli mi, ürün senin mi...); yanlışsa sebebi yazılıp aynı soru tekrar soruluyor, boş bırakılırsa işlemden vazgeçiliyor. Bir kural yine de ihlal edilirse `error_text` hata kodunu Türkçe mesaja çeviriyor (örneğin GV002 → "Bakiye yetersiz.") ve menü devam ediyor. `2>/dev/null` psql'in kendi İngilizce hata satırlarını gizliyor; mesajlar menüde zaten Türkçe gösteriliyor.

Demo hesaplar:

| Rol | Giriş | Şifre |
|---|---|---|
| Oyuncu | `idil` | `idil123` |
| Oyuncu | diğer kullanıcılar (ör. `berrygamer1`) | `gamevault` |
| Yayıncı | şirket adı (ör. `ConcernedApe`, `Gameloft`) | `publisher123` |
| Admin | `idil@gamevault.test` | `admin123` |

## Dataset

Dataset'i kendimiz oluşturduk, iki parçadan oluşuyor.

**1. Katalog (`data/catalog/`, elle hazırlandı).** CSV dosyaları `\copy` ile okunuyor ve tablolara doğrudan değil API fonksiyonlarıyla ekleniyor, böylece bütün kurallar veriye de uygulanıyor.

| Dosya | Satır | İçerik |
|---|---|---|
| `games.csv` | 55 | Oyunlar (Stardew Valley, Disney Dreamlight Valley, Coral Island, Hades…), yayıncı, geliştirici, etiket, platform |
| `dlcs.csv` | 17 | Ek paketler ve ana oyunları |
| `bundles.csv` | 9 | Paketler ve içerikleri |
| `companies.csv` | 60 | Şirketler (geliştirici, yayıncı ya da ikisi birden) |
| `tags.csv` | 29 | Etiketler |
| `achievements.csv` | 41 | Başarımlar (listede olmayan oyunlara 5 genel başarım eklenir) |
| `items.csv` | 34 | Oyun içi eşyalar |
| `admins.csv` | 3 | Yöneticiler |

Fiyatlar GameVault'un kendi TL fiyatlarıdır.

**2. Kullanıcı ve hareket verisi (`sql/51_generate.sql`, SQL ile üretildi).** `setseed` ile her kurulumda aynı veri çıkar. Üretim sadece function'larla yapılıyor; 50 000 sipariş denemesi `\gexec` ile 2 000'lik parçalara bölünüp her parça ayrı transaction'da çalışıyor. Yaş sınırı, yetersiz bakiye gibi kurallara takılan denemeler atlanıyor.

| Tablo | Satır (yaklaşık) |
|---|---|
| app_user | 5 000 (%8'i 18 yaş altı, 50'si banlı) |
| orders / order_line | 45 000 / 59 000 |
| license | 62 000 |
| wallet_tx | 113 000 |
| play_session / unlock / review | 20 000 / 25 000 / 7 000 |
| item / listing | 5 000 / 3 000 |
| refund_req | 300 |

İlk kullanıcı `idil`. Stardew Valley ve Disney Dreamlight Valley'e sahip, oynama geçmişi ve incelemeleri var; demo için kullanılabilir.

Üretilen verinin tamamını CSV olarak dışa aktarmak için:

```bash
psql -U postgres -d gamevault -f export_dataset.sql
```

Dosyalar `data/export/` klasörüne yazılır (yaklaşık 18 MB, her kurulumda yeniden üretilebildiği için git'e eklenmiyor).

## Testler

Testlerin hepsi `tests/` klasöründe ve kurulumdan sonra çalıştırılıyor. Birim testleri ve T5, T6, güvenlik testi sonunda `ROLLBACK` yapıyor, veritabanını değiştirmiyor.

```bash
psql -U postgres -d gamevault -f tests/run_unit_tests.sql
```

140 birim testi (şema, cüzdan, sepet, anahtar, oturum, pazar, iade, ban, giriş) kendi küçük verisini kuruyor ve PASS/FAIL tablosu basıyor.

| Test | Ne gösteriyor | Nasıl çalışır |
|---|---|---|
| T1 | Aynı ilanı iki kişi alamaz | `t1_setup.sql`, sonra iki terminalde aynı anda `t1_session_a.sql` ve `t1_session_b.sql`. B, A'yı bekler ve GV010 alır |
| T2 | 50 istemci aynı ilanı alır, sadece biri başarır | `t2_setup.sql`, iki `pgbench` komutu, `t2_report.sql` |
| T3 | Aynı bakiye iki kez harcanamaz (50 TL, iki 40 TL'lik alım) | `t1_setup.sql`, sonra aynı anda `t3_session_a.sql` ve `t3_session_b.sql`. B GV002 alır, bakiye 10 TL kalır |
| T4 | Defter tutarlı, para korunuyor | `t4_ledger_check.sql` |
| T5 | İade kuralları (14 gün, 120 dakika) | `t5_refund.sql` |
| T6 | İkinci lisans, kullanılmış anahtar, lisanssız inceleme | `t6_constraints.sql` |
| T7 | GIN index'li ve index'siz arama | `t7_search_index.sql` |
| Güvenlik | Oyuncu rolü tablolara ve şifre özetlerine erişemez, sadece API'yi çağırır | `security_check.sql` |

T2 komutları:

```bash
pgbench -U postgres -n -c 50 -j 50 -t 1 -f tests/t2_pgbench_lock.sql gamevault
pgbench -U postgres -n -c 50 -j 50 -t 1 --max-tries=10 -f tests/t2_pgbench_ssi.sql gamevault
```

İki yöntem de aynı sonucu veriyor: 1 satış, 49 GV010. Kilit yönteminde (A) istemciler sırayla bekliyor; SSI yönteminde (B) 49 transaction serialization hatası alıp pgbench tarafından yeniden deneniyor.

## Hata kodları

| Kod | Anlamı |
|---|---|
| GV001 | Kullanıcı banlı |
| GV002 | Yetersiz bakiye |
| GV003 | Sepet boş |
| GV004 | Ürüne zaten sahip |
| GV005 | Yaş sınırı |
| GV006 | Hediye kuralı (arkadaş değil ya da kendine) |
| GV007 | Anahtar geçersiz ya da kullanılmış |
| GV008 | İade kuralı |
| GV009 | Yayıncıya ödenecek tutar yok |
| GV010 | İlan aktif değil |
| GV011 | Pazar kuralı (sahiplik, fiyat, kendi ilanı) |
| GV012 | Aktif lisans gerekiyor |
| GV013 | DLC için ana oyun gerekiyor |
| GV014 | Yetki yok (başka yayıncının ürünü, admin değil) |
| GV015 | Defter kuralı (append-only, sıfır toplamlı transfer) |
| GV016 | Ürün özelleştirme kuralı (alt sınıf, paket içeriği) |
| GV017 | Oyun oturumu kuralı |
| GV018 | Arkadaşlık kuralı |
| GV019 | Geçersiz değer (tutar, şifre uzunluğu vb.) |
| GV020 | SSI yöntemi SERIALIZABLE dışında çağrıldı |
| GV021 | İnceleme zaten yazılmış |
| GV022 | Kullanıcı adı/e-posta ya da şifre yanlış |
