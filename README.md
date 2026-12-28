# eljees.github.io

Публичная страница: **https://eljees.github.io**

Портфолио публикаций и выступлений Юрия Туманова — AppSec / MLSecOps, evidence-first триаж SAST
на локальных языковых моделях.

## Устройство

Одна статическая страница без сборки и без внешних зависимостей: `index.html` содержит разметку,
стили и переключатель RU/EN/中文. GitHub Pages отдаёт её как есть — ничего собирать и деплоить не нужно,
достаточно `git push`.

- тёмная тема с учётом системной настройки `prefers-reduced-motion`;
- язык переключается кнопками RU, EN и 中文 (упрощённый китайский), выбор запоминается в `localStorage`;
- прямая ссылка [中文](https://eljees.github.io/?lang=zh) открывает перевод. Для английского и русского работают `?lang=en` и `?lang=ru`. Параметр ссылки имеет приоритет над сохранённым выбором;
- у переводимых текстов заполняются `data-ru`, `data-en` и `data-zh`, у иллюстраций — `alt`, `data-alt-en` и `data-alt-zh`. Для длинных статей используются блоки `.press-text` с `lang="ru"`, `lang="en"` и `lang="zh-Hans"`;
- вёрстка адаптивная, максимальная ширина колонки 820 px.

## Яндекс.Метрика

Счётчик `112396476` подключён в конце `index.html`. Включены clickmap (карта кликов),
trackLinks (учёт переходов по внешним ссылкам) и accurateTrackBounce (точный показатель отказов);
Вебвизор и ecommerce не используются — на статичной странице им нечего писать.

Авторазметка ссылок в настройках счётчика не нужна: она подставляет метки `ym_*` в переходы
из Яндекс.Директа, а рекламы здесь нет.

## Обновление

Правишь `index.html`, коммитишь, пушишь — страница обновляется за минуту-две.

```bash
git add -A && git commit -m "обновил портфолио" && git push
```

Полный реестр (включая поданные и неотобранные заявки) ведётся отдельно в репозитории
[tumanov-portfolio](https://github.com/Eljees/tumanov-portfolio).

<a id="github-activity"></a>
## Как считаем вклад в открытый код

[Снимок данных](oss-stats.json) содержит дату создания аккаунта и время проверки в UTC. PR и коммиты считаются за всё время работы аккаунта.

- **Pull requests.** [Публичные PR Eljees в сторонних репозиториях](https://github.com/search?q=is%3Apr+author%3AEljees+-user%3AEljees+is%3Apublic&type=pullrequests) за всё время. Разбивка на принятые, открытые и закрытые без слияния отражает их статус на дату проверки. Каждый репозиторий с принятым PR считается одним проектом.
- **Коммиты.** Суммируем коммиты, которые GitHub [засчитал в профиле](https://docs.github.com/en/account-and-profile/reference/profile-contributions-reference) с момента создания аккаунта. Из `commitContributionsByRepository` берём только публичные репозитории, собственные и сторонние. Запрашиваем непересекающиеся интервалы и проверяем полноту каждого ответа.
- **Пуши.** Считаем события `push` и `force_push` пользователя Eljees во всей доступной [истории активности](https://docs.github.com/en/rest/repos/repos#list-repository-activities) его публичных репозиториев, включая форки. Этот журнал не гарантирует сохранность ранних событий. Создание веток и слияния PR учитываются GitHub отдельно.

Для проверки нужны PowerShell 7, Python 3.9+ и авторизованный GitHub CLI. Скрипт ожидает соседний каталог `tumanov-portfolio` для записи реестра.

```powershell
pwsh -File ./tools/update-oss-stats.ps1 -VerifyOnly
pwsh -File ./tools/update-oss-stats.ps1 -WriteOnly
```

Первая команда только сверяет данные. Вторая обновляет файлы сайта и реестра локально. Без этих параметров скрипт также выполняет commit и push в обоих репозиториях. Профиль GitHub обновляется отдельно.

## Где ещё

- Реестр публикаций и выступлений — https://github.com/Eljees/tumanov-portfolio
- Google Scholar — https://scholar.google.com/citations?user=iH0LwcAAAAAJ
- LinkedIn — https://www.linkedin.com/in/yury-tumanov-bb55b531/

## Презентации

Папка `slides/` — PDF-версии докладов, на них ссылается страница:

- `slides/Tumanov_ZeroFalse_ISCRA_2026.pdf` — ISCRA Talks 2026
- `slides/Tumanov_ZeroFalse_OFFZONE_2026.pdf` — OFFZONE 2026, трек AppSec.Zone
- [Microsoft Research Summer School 2011](slides/Tumanov_MSR_Cambridge_2011_Poster.pdf) — стендовый доклад, Кембридж, 27 июня — 1 июля 2011 года
- [«УМНИК-Сколковец»](slides/Tumanov_UMNIK_Skolkovo_2011.pdf) — презентация проекта, Москва, 15 марта 2011 года
