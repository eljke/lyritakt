# Реализуемость и источники

Проверка 12 декабря 2026 года. Целевой сценарий — Яндекс Музыка на iPhone, штатный CarPlay в Geely Cityray 2024 российского рынка. Комплектация, версия ГУ, модель и прошивка iPhone требуют физической проверки.

## Apple и автомобиль

- Apple CarPlay Developer Guide, октябрь 2026. В разделе дополнительных правил для аудиоприложений прямо запрещены тексты песен. В отдельном разделе про Live Activities есть описание компактной карточки и допуска приложений без CarPlay entitlement. Разрешение на тексты в этой поверхности и публичная гарантия показа только при парковке не подтверждены. Решение — никаких строк песни в состоянии или представлениях расширения. [Руководство Apple](https://developer.apple.com/download/files/CarPlay-Developer-Guide.pdf)
- iOS 26 использует `ActivityFamily.small` в CarPlay. Карточка неинтерактивна, её размещает система. Допустимое содержимое в проекте ограничено названием, исполнителем и состоянием, а переключение карточки находится на iPhone. [WWDC25](https://developer.apple.com/videos/play/wwdc2025/216/) · [Human Interface Guidelines](https://developer.apple.com/design/human-interface-guidelines/live-activities)
- Apple ограничивает объём статических и динамических данных 4 КБ и активную фазу восемью часами. Расширение не может само получать данные из сети. Сокет приложения отменяется при уходе в фон. При длительном отсутствии обновлений карточка показывает устаревшие данные без последнего названия. Поддерживаемый фокус — открытое приложение. Частота получения кадров, показ карточки после блокировки и обновления на реальном iPhone не измерены. [ActivityKit](https://developer.apple.com/documentation/activitykit/displaying-live-data-with-live-activities)
- Geely указывает вертикальный экран 13,2″, а руководство для Cityray описывает CarPlay и рекомендует кабель с сертификацией Apple MFi. Реальные размеры области CarPlay и беспроводной режим конкретного ГУ требуют проверки. ADB в проекте не используется. [Спецификация](https://www.geely-motors.com/model/cityray/) · [Руководство к мультимедиа](https://www.geely-motors.com/usermanual-model-11-cityray-expl-multi_8291722349864124574.pdf#page=25)

## Сравнение основ

| Основа | Проверенные материалы | Решение |
|---|---|---|
| DriveVerse | MIT, iOS 26, исходники XcodeGen, Apple Music и Spotify, фоновый режим location. [Код f79fffd](https://github.com/praveetgupta/driveverse/tree/f79fffd5bf74847c32b66ef8d69df7a102564600) | Своя реализация для Ynison |
| LyricsIsland-driveverse | MIT, iOS 26, CI, Apple Music и location. Готовые артефакты форка не подтверждают целевой сценарий. [Код 55acc77](https://github.com/M-E-L-S/LyricsIsland-driveverse/tree/55acc772e5d04e02f6719939546cc29bc94804d2) · [Релизы](https://github.com/M-E-L-S/LyricsIsland-driveverse/releases) | Своя реализация и CI |
| CarLyrics, eli-manning | iOS 26, Spotify, App Groups, фоновое аудио и location, есть генерация тишины. В корне проверенного commit лицензия отсутствует. [Код a91ab53](https://github.com/eli-manning/CarLyrics/tree/a91ab533881a75174866967674fb10722d98b5d3) | Код не заимствован |
| Самостоятельный SwiftUI и ActivityKit | Публичные Apple API. Автономный парсер LRC, SQLite/сервер/Push не требуются. Ynison остаётся экспериментальным | Выбрано |

Исходный Swift-код написан для этого проекта. Python-диагностика устанавливает зависимость отдельно, под LGPL-3.0-only. Эта библиотека и код других приложений в IPA не включены. Встроенные строки демо вымышленные.

## Ynison, доступ и тексты

- Аудит Python-референса версии 3.2.3 охватывал модели, редиректор, заголовок WebSocket, сериализацию BetterProto в camelCase, обработку ошибок, регистрацию неактивного пульта, позицию и активное устройство. Клиент отправляет один регистрационный кадр на сессию. Регистрация меняет список подключённых устройств на сервере. Перехват, очереди, команды play/seek и изменение громкости отсутствуют. Перехват нужно отдельно исключить на живом аккаунте. [Исходники eccf408](https://github.com/MarshalX/yandex-music-api/tree/eccf4080a01e114bd50aa37539704d19d2c97306/yandex_music/ynison)
- Адаптер принимает только TLS и проверяет домен маршрутизации, применяет таймауты и backoff, прекращает повтор при распознанных 401, 403 и несовместимой схеме. Автоматический выбор возможен при единственном доступном устройстве iOS. При неоднозначности пользователь выбирает устройство. Только совпадение его ID с активным включает показ трека. Серверное время кадра используется для первичной оценки позиции, локальное монотонное время — для оценки продвижения после приёма. Задержка и синхронизация часов в живой сессии не измерены.
- Официальная документация Яндекс OAuth описывает выдачу токена для API с разрешениями. Публичный сценарий выдачи разрешения для Ynison не подтверждён. Встроенный `device_auth` сторонней библиотеки по умолчанию использует client ID Android-приложения Яндекс Музыки. Проект не переносит его в приложение или диагностический скрипт. В UI есть ввод локально выданного токена и удаление из Keychain. [Яндекс OAuth](https://yandex.ru/dev/id/doc/ru/register-api) · [Исходник device_auth](https://github.com/MarshalX/yandex-music-api/blob/eccf4080a01e114bd50aa37539704d19d2c97306/yandex_music/_client/device_auth.py)
- Метод `tracks_lyrics` поддерживает LRC при авторизации, использует подписанный запрос и возвращает ссылку. Доступность API и права на использование текстов не подтверждены. Личный режим читает локальный LRC для конкретного трека. LRCLIB и распознавание звука не подключены. [Условия Яндекс Музыки, пп. 2.6–2.8](https://yandex.ru/legal/music_termsofuse/ru/) · [Реализация tracks_lyrics](https://github.com/MarshalX/yandex-music-api/blob/eccf4080a01e114bd50aa37539704d19d2c97306/yandex_music/_client/tracks.py#L171)
- Токен хранится в Keychain с доступом на разблокированном iPhone. LRC и список устройств хранятся в памяти. В расширение передаётся только короткая карточка, сетевые запросы к источникам и логи приложения не содержат локальный LRC.

## Подпись и CI

GitHub Actions `macos-15`, Xcode 26.3, SDK iOS 26.2. Симулятор выбирается из установленных iPhone с iOS 26. Проект проверен на стандартном раннере. Репозиторий стал публичным по решению владельца. Сборка запускается вручную. [Образ раннера](https://github.com/actions/runner-images/blob/main/images/macos/macos-15-Readme.md) · [Учёт GitHub Actions](https://docs.github.com/billing/managing-billing-for-your-products/managing-billing-for-github-actions/about-billing-for-github-actions)

Personal Team имеет срок профиля 7 дней. Для приложения и WidgetKit нужен отдельный App ID для соответствующего bundle. Бесплатная переподпись и регистрация расширения на реальном iPhone остаются частью приёмки. [Apple Personal Team](https://developer.apple.com/help/account/basics/about-your-developer-account/) · [AltStore App IDs](https://faq.altstore.io/altstore-classic/app-ids)
