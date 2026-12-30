# Session Pet

[English](README.md) · **Türkçe**

Ekranında duran küçük bir piksel arkadaş. Bir Claude Code oturumu bittiğinde, sana bir soru sorduğunda ya da seni beklediğinde yanında bir kart açar. Karta tıklayınca o oturumun penceresi öne gelir.

Aynı anda birden fazla Claude oturumu çalıştırıyorsan, hangisinin bittiğini takip etmek zorunda kalmazsın.

![Kartlar ve karakter](docs/preview.png)

![Günlük özet, mini petler ve konuşma balonları](docs/extras.png)

## Özellikler

- **Her oturuma doğru isim.** `/rename` ile verdiğin adı, yoksa Claude'un otomatik başlığını, o da yoksa proje klasörünün adını kullanır.
- **Soruyu kartta gösterir.** Claude bir seçenek sorduğunda soru ve seçenekler kartta görünür. Pencereyi değiştirmeye değip değmeyeceğini hemen anlarsın.
- **"Bitti" ile "seni bekliyor"u ayırır.** Claude cevabını bir soruyla bitirirse kart "bitti" demez, "seni bekliyor" der ve soruyu gösterir. Arka planda hâlâ çalışan bir iş varsa kart gelmez.
- **Özet.** İstersen kart, oturumun ne yaptığını 3 ya da 6 maddeyle özetler.
- **Tıkla, oturuma git.** Terminal.app ve iTerm2'de doğru sekmeyi öne getirir. Claude masaüstü uygulamasındaki oturumlar için uygulamayı açar.
- **Kartlar üst üste dizilir.** Aynı anda dört oturum biterse dört ayrı kart görürsün. Üzerine gelince kart kaybolmaz.
- **Altı kişilik:** Düz, Nazik, Coşkulu, Rahat, Kâhya, Yaramaz.
- **İzinleri pet'ten onayla.** Claude bir izin istediğinde (örneğin bir komut çalıştırmak için) pet'te komutu gösteren bir kart açılır: **İzin ver**, **Oturum boyunca**, **Reddet** ya da **Claude'da sor**. Menüdeki **İzinleri buradan onayla** ile kapatabilirsin.
  - Pet hiçbir izni kendisi vermez. Tıklamazsan yaklaşık 2 dakika sonra kart kapanır ve izin her zamanki gibi Claude'da sorulur. Pet kapalıysa hiçbir şey beklemez.
  - **Oturum boyunca**, yalnızca Claude Code'un o istek için önerdiği izin kuralını kullanır ve onu sadece bu oturum için ekler. Ayar dosyalarına hiçbir şey yazılmaz. "Tüm izinleri atla" gibi modlara geçiş önerileri yok sayılır.
  - Ekran kontrolü gibi Claude uygulamasının kendi onay kartıyla sorduğu izinler pet'e gelmez, yalnızca Claude'da onaylanır.
  - Cevap, yalnızca o isteği bekleyen hook'un okuduğu, rastgele adlı ve sadece senin okuyabildiğin bir dosyayla iletilir.
- **Türkçe ve İngilizce.** Menüdeki **Dil / Language** ayarı **Otomatik**'teyken her kart, o oturumda Claude hangi dilde cevap veriyorsa o dilde yazılır. İstersen hep Türkçe ya da hep İngilizce yapabilirsin. Claude'un kendi İngilizce uyarıları (izin istekleri gibi) Türkçe kartlarda Türkçeye çevrilir.
- **Sesler:** macOS'un 14 sistem sesi, ya da `~/.claude/pet/sounds` klasörüne bıraktığın kendi seslerin. Bitti ve soru için ayrı ses seçebilirsin.
- **Gece ve gündüz modu.**
- **Claude ne yapıyorsa onu yapar.** Bir oturum çalışırken pet onu canlandırır: Claude dosya okurken gözlük takıp kitap okur, komut çalıştırırken laptopta yazar, kod yazarken baret takıp çekiç sallar, internette ararken dürbünle bakar, düşünürken düşünce balonu çıkar. Bir adım hata verirse gözleri ✕ olur ve yıldızlar görür.
- **Her oturuma bir mini pet.** Aynı anda iki ya da daha fazla oturum çalışınca her biri için küçük bir pet dizilir. Renkleri, projenin [claude-statusline](https://github.com/PokerFaceErza/claude-statusline)'daki rengiyle aynıdır. Üzerine gelince adını görürsün, tıklayınca o oturuma gidersin.
- **Gezmeye çıkar.** Nereye bırakırsan orası onun evidir. Arada bir ekranın altında yürür, pencerelere tırmanıp üst kenarında gezer ya da kahraman kostümünü giyip ekranın üstüne kanca atar, menü çubuğunun altında baş aşağı yürür. Aşağıya süper kahraman inişiyle iner: tek diz, tek yumruk, bolca toz. Sonra kancasıyla evine döner. Üstünde durduğu pencereyi taşırsan onunla gider, kapatırsan aşağı düşer.
- **Mevsimlik kıyafetler.** Aralıkta Noel Baba şapkası, yılbaşında parti şapkası, yaz günlerinde güneş gözlüğü, gece yarısından sonra pijama. İstersen **Kıyafet** menüsünden kendin seçersin.
- **Konuşur.** Tıklayınca bir şey söyler, günde bir kez de selam verir.
- **Mola hatırlatır.** 50 dakika aralıksız bilgisayar başında kalırsan su içmeni ya da gerinmeni önerir (menüden 25, 90 ya da kapalı).
- **Akşam özeti.** 21:00'den sonra günün oturumlarını, biten işleri ve Claude'un ne kadar çalıştığını gösteren bir kart çıkar. Menüdeki **Bugünün özeti** ile istediğin an bakabilirsin.
- **Kendi kendine yaşar.** Boşta dururken göz kırpar, etrafına bakar, yürür, el sallar, dans eder, şarkı söyler, düşünür (`?`) ve parıldar. Fareyi gözleriyle takip eder.
- **Numaraları var.** Bilgisayarını çıkarıp kod yazar, halter kaldırır, pipetle meyve suyu içer, kulaklıkla müzik dinler, kahve içer, pizza yer. Bunları kendi kafasına göre yapar. Menüdeki **Numaralar** listesinden istediğini sen de yaptırabilirsin. Kendi kendine yapmasını istemezsen aynı menüden kapatabilirsin.
- **Başını okşa.** Fareyi başının üstünde gezdirince yanakları pembeleşir, kalpler çıkar.
- **Tepki verir.** Bir oturum bitince konfetiyle parti yapar. Bir soru seni beklerken başının üstünde `!` çıkar ve sana el sallar. Uzun süre bir şey olmazsa uyur (`z z`), dokununca gerinerek uyanır.
- **Sürükle bırak.** Karakteri istediğin yere taşı, yeri hatırlanır. Taşırken bacaklarını sallar. Boyutu küçük, orta ya da büyük seçebilirsin.
- **`⌃⌥⌘P`** ile gizle ya da göster. Menü çubuğunda da bir simgesi var.
- **İzin gerekmez, internet kullanmaz.** Erişilebilirlik ya da ekran kaydı izni istemez, hiçbir yere veri göndermez. Claude'u canlandırmak için yalnızca son aracın adına ve hata verip vermediğine, pencerelerin de yalnızca konumuna bakar. Günlük sayılar `~/.claude/pet/stats.json` dosyasında kalır. Kartlara yazılan metinlerdeki anahtar ve şifreye benzeyen her şey gizlenir.

## Kurulum

macOS 13 veya üstü. Gereken tek şey Xcode Command Line Tools (`xcode-select --install`) ve `jq`. İkisi de çoğu Mac'te zaten vardır.

```bash
git clone https://github.com/PokerFaceErza/session-pet.git
cd session-pet
./install.sh
```

Kurulum şunları yapar:

1. Uygulamayı derler ve `~/Applications/Session Pet.app` olarak kopyalar.
2. Hook script'ini `~/.claude/hooks/session-pet-hook.py` olarak kopyalar.
3. `~/.claude/settings.json` dosyasına `Stop`, `Notification`, `PreToolUse` ve `PermissionRequest` hook'larını ekler. Dosya önce yedeklenir, mevcut hook'larına dokunulmaz.
4. Girişte otomatik başlatmayı açar ve karakteri başlatır.

Karakter ekranın sağ tarafında belirir. **Tıklayınca** konuşur, **sağ tıklayınca** (ya da çift tıklayınca) menüsü açılır. Menüden **Test balonu**'nu seç. Yeni davranışları **Davranış** menüsünden tek tek kapatabilirsin.

Kaldırmak için:

```bash
./uninstall.sh
```

## Nasıl çalışır

```
Claude Code olayı (Stop / Notification / PreToolUse / PermissionRequest)
        │
        ▼
~/.claude/hooks/session-pet-hook.py
        │  oturum adını ~/.claude/sessions/<pid>.json içinden bulur
        │  özet ve soruyu konuşma kaydından çıkarır, gizli bilgileri siler
        ▼
~/.claude/pet/inbox.jsonl          ← her olay için tek bir JSON satırı
        │
        ▼
Session Pet.app                    ← dosyayı izler, kartı gösterir
```

Hook ve uygulama arasında soket ya da port yok, sadece bir dosya var. Uygulama kapalıyken gelen olaylar zararsızca dosyada kalır. Hook her zaman 0 koduyla çıkar, yani Claude'u asla yavaşlatmaz ya da durdurmaz.

## Dosyalar

```
Sources/main.swift            uygulama: kartlar, menü, olay takibi
Sources/Pet.swift             karakter: çizim, ifadeler, animasyonlar
Sources/Live.swift            çalışan oturumların o an ne yaptığı
Sources/Roam.swift            yürüme, pencerelere tırmanma, düşme
Sources/Grapple.swift         kanca ve ipi
Sources/Hero.swift            kahraman kostümü ve inişi
Sources/Minis.swift           her oturuma bir mini pet
Sources/Extras.swift          kıyafetler, konuşma, mola, günlük özet
Sources/SelfTest.swift        testler (`SessionPet --selftest`)
hooks/session-pet-hook.py     Claude Code hook köprüsü
build.sh                      .app paketini derler
install.sh / uninstall.sh
```

## Teşekkür

Fikir [mattypark/claudeaiagentreminderguy](https://github.com/mattypark/claudeaiagentreminderguy) projesinden geliyor. Bu sürüm Hammerspoon yerine tek parça yerel bir Mac uygulaması olarak sıfırdan yazıldı. Karakter, Claude Code'un piksel maskotundan esinlenip kodla çizildi; görsel dosyası kullanılmıyor.

Bu, Anthropic'in resmi bir projesi değildir.
