# JKGoingX alt ajanları

| Alt ajan | Görev | Antigravity | Codex | OpenCode |
| --- | --- | --- | --- | --- |
| `product-manager` | MVP kapsamı, çok platformlu kullanıcı akışı ve kabul ölçütleri | `flash` | `gpt-6.3-astra` (`low`) | `opencode/muse-ember-1.1-free` |
| `flutter-engineer` | Flutter ekranları, duyarlı yerleşim ve servis entegrasyonu | `pro` | `gpt-6.3-astra` (`low`) | `opencode/muse-ember-1.1-free` |
| `local-data-engineer` | Drift (SQLite/Web), yerel depo, oturum servisi ve süre hesapları | `pro` | `gpt-6.3-astra` (`low`) | `opencode/muse-ember-1.1-free` |
| `qa-engineer` | Bağımsız inceleme, birim/widget testleri ve platform doğrulaması | `flash` | `gpt-6.3-astra` (`low`) | `opencode/muse-ember-1.1-free` |

## Ortak beceriler (Skills)

Üç araç da (Antigravity, Codex, OpenCode) proje kökündeki `.agents/skills/` altındaki standart becerileri okur:
- `mvp-planning` — MVP kapsamı, öncelik ve kabul ölçütleri
- `flutter-time-tracking` — Sayaç yaşam döngüsü, Drift/SQLite kalıcılığı ve süre hesapları
- `cross-platform-acceptance-testing` — Kabul senaryoları, regresyon ve çok platformlu doğrulama

## Antigravity

Proje kökündeki `.agents/agents/` altında dört rol tanımlıdır (`pro` ve `flash` katmanlarıyla).

## Codex

Ana oturum için `.codex/config.toml`, dört uzman ajan için `.codex/agents/*.toml` dosyalarında `gpt-6.3-astra` ve `model_reasoning_effort = "low"` ayarlanır. Proje becerileri (`.agents/skills/*/SKILL.md`) onları kullanan ajanın modeliyle çalışır.

## OpenCode

Proje kökündeki `.opencode/agents/` altında dört alt ajan tanımlıdır; tamamı `opencode/muse-ember-1.1-free` kullanır. Ana sohbet modelini `/models` ile seçebilir, katalog erişimini `opencode models` ile kontrol edebilirsin.

## Geliştirme ortamı kontrolü

```bash
flutter doctor
flutter analyze
flutter test
```

## İlk deneme

Projeyi yeni çalışma alanı olarak açıp ana ajana şu isteği verebilirsin:

> `product-manager` alt ajanını kullanarak 1. geliştirme diliminin kabul ölçütlerini netleştir; ardından `local-data-engineer` ve `flutter-engineer` için dosya kapsamını belirle.
