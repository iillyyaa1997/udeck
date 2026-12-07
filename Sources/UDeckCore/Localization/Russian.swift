import Foundation

/// uDeck по-русски.
///
/// Написано, а не переведено дословно: там, где английская фраза строится
/// иначе, взята та, которую сказал бы русский человек. Названия — uDeck, macOS,
/// Developer ID, Mac — остаются как есть.
struct Russian: Vocabulary {
    func callAsFunction(_ phrase: Phrase) -> String {
        switch phrase {

        // Меню в строке состояния
        case .menuShowPanel: "Показать uDeck"
        case .menuRefreshAll: "Обновить все плагины"
        case .menuSettings: "Настройки…"
        case .menuQuiet: "Тихо — без звуков"
        case .menuOpenPluginsFolder: "Открыть папку плагинов"
        case .menuCopyDiagnostics: "Скопировать диагностику"
        case .menuQuit: "Завершить uDeck"

        // Главное меню
        case .menuEdit: "Правка"
        case .menuUndo: "Отменить"
        case .menuRedo: "Повторить"
        case .menuCut: "Вырезать"
        case .menuCopy: "Скопировать"
        case .menuPaste: "Вставить"
        case .menuSelectAll: "Выбрать все"

        // Окно настроек
        case .settingsWindowTitle: "Настройки uDeck"
        case .sectionGeneral: "Общие"
        case .sectionOpening: "Появление"
        case .sectionLook: "Вид"
        case .sectionPlugins: "Плагины"
        case .sectionAbout: "О программе"
        case .sectionSounds: "Звуки"
        case .soundsNotices: "Уведомления"
        case .soundsVolume: "Громкость"
        case .soundsListen: "Прослушать"
        case .soundsQuietNote: "То же, что в меню uDeck в строке меню"
        case .soundsNote: "Касается всех звуков uDeck: у каждого чата свой, «нужен ты», «сделано», «обновление», «лимит», «ошибка». Громкость Mac не меняется."

        // Появление
        case .openingEdgeGroup: "Курсор у верхнего края"
        case .openingGestureToggle: "Открывать движением курсора к верхнему краю"
        case .openingWhereItFires: "оранжевое — где срабатывает"
        case .openingWhereItFiresDescribed:
            "Где срабатывает: узкая полоса у верхнего края экрана, вокруг выреза и немного шире него."
        case .openingPauseFirst: "Подождать у края"
        case .openingPauseHelp: "Меньше — быстрее, больше — меньше случайных открытий"
        case .openingPushPast: "Или продавить за край"
        case .openingStayQuiet: "Не открывать снова"
        case .openingShortcutGroup: "Сочетание клавиш"
        case .openingShortcutToggle: "Открывать сочетанием"
        case .openingShortcutHint: "Нажмите на поле и затем новое сочетание"
        case .openingShortcutRecordingHint: "Нажмите новое сочетание, Esc — отменить"
        case .openingShortcutPrompt: "Нажмите…"
        case .openingShortcutField(let shortcut): "Сочетание \(shortcut), нажмите, чтобы записать другое"
        case .openingNeedsModifier:
            "Добавьте ⌃ или ⌘ — без них эта клавиша отбирается у всех приложений на этом Mac."
        case .openingNotBindable:
            "Эту клавишу uDeck назначить не может — подойдут буквы, цифры, F1–F12, стрелки и клавиши вроде пробела, Return или Delete."
        case .openingTypesText:
            "Только с ⇧ или ⌥ эта клавиша набирает текст или двигает по нему курсор во всех приложениях — добавьте ⌃ или ⌘."
        case .openingMenuCommand:
            "⌘ с одной клавишей — команда меню почти во всех приложениях, как ⌘W или ⌘Q, — добавьте ⌃, ⌥ или ⇧."
        case .openingShortcutTaken(let shortcut):
            "\(shortcut) уже занято другим приложением — запишите другое сочетание."
        case .openingBehaviour: "Поведение"
        case .openingRetract: "Убирать при переходе в другое приложение"
        case .openingHeldLeave: "Когда мышь уходит с открытой панели"
        case .lookIslandGroup: "Шторка"
        case .lookNotchAttention: "Экран с челкой"
        case .lookNotchAttentionChoice(let choice):
            switch choice {
            case .earsWhileWaiting: "Ушки, когда агент ждёт"
            case .glowAlongTheEdge: "Свечение по краю челки"
            case .earsAlways: "Ушки всегда"
            }
        case .lookIslandGlows: "Подсвечивать шторку, когда агент ждёт"
        case .lookIslandGlowsHelp: "На мониторе без челки шторка светится тем же цветом"
        case .lookIslandPreview: "Предпросмотр"
        case .lookIslandPreviewWaiting: "Агент ждёт"
        case .lookIslandPreviewIdle: "Не ждёт"
        case .lookIslandPreviewNotch: "С челкой"
        case .lookIslandPreviewNoNotch: "Без челки"
        case .openingHeldLeaveChoice(let leave):
            switch leave {
            case .backAsItWas: "Убирать, наведением — как была"
            case .backAsAPeek: "Убирать, наведением — подглядывание"
            case .stays: "Не убирать"
            }
        case .openingEmptyClick: "Клик по пустому месту панели"
        case .openingEmptyClickChoice(let click):
            switch click {
            case .closes: "Закрывает панель"
            case .nothing: "Ничего не делает"
            }
        case .openingFullscreen: "Открывать поверх полноэкранных приложений"
        case .openingKeepPolling: "Продолжать выполнять плагины, пока панель убрана"
        case .openingPermissions:
            "uDeck не просит у macOS никаких разрешений. Он следит за курсором, для чего разрешение не нужно, и регистрирует одно сочетание клавиш — это не то же самое, что следить за клавиатурой."

        // Вид
        case .lookLightLook: "Светлый вариант"
        case .lookDarkLook: "Тёмный вариант"
        case .lookBuiltIn: "Встроенные"
        case .lookSaved: "Сохранённые"
        case .lookLight: "Светлый"
        case .lookDark: "Тёмный"
        case .lookLightFromHour(let hour): "Светлый с \(hour):00"
        case .lookDarkFromHour(let hour): "Тёмный с \(hour):00"
        case .lookGlass: "Стекло"
        case .glassRegular: "Обычное"
        case .glassClear: "Прозрачное"
        case .lookTintCoversMaterial(let percent):
            "При заливке \(percent) % разница почти не видна — заливка перекрывает материал. Убавьте её, чтобы различить."
        case .lookAmount: "Количество"
        case .lookTint: "Заливка"
        case .tintLighter: "Светлее"
        case .tintDarker: "Темнее"
        case .lookStrength: "Сила"
        case .lookTintColour: "Цвет заливки"
        case .lookStates: "Состояния"
        case .lookStateAllTogether: "Настроить все вместе"
        case .stateNotchIsTheIsland: "на этом экране остров рисует чёлка"
        case .stateDropToSeparate: "Перетащи сюда, чтобы настроить отдельно"
        case .lookSharedEverywhere: "Одинаково во всех состояниях"
        case .lookStateLink: "Связать"
        case .lookStateUnlink: "Разъединить"
        case .lookStateMixed: "Выделены состояния из разных связок"
        case .lookEditingEverything: "Правим все состояния"
        case .lookEditingStates: "Правим"
        case .lookEditingCount(let n):
            switch n % 10 {
            case 1 where n % 100 != 11: "Правим \(n) состояние"
            case 2...4 where !(11...14).contains(n % 100): "Правим \(n) состояния"
            default: "Правим \(n) состояний"
            }
        case .statePhaseCollapsed: "Закрыт"
        case .statePhasePeek: "Наведён"
        case .statePhaseOpen: "Раскрыт"
        case .statePhaseFullscreen: "На весь экран"
        case .stateSurroundingOrdinary: "Обычно"
        case .stateSurroundingFullscreen: "Другое приложение на весь экран"
        case .lookQuietLevel: "Видно"
        case .lookText: "Текст"
        case .lookBrightness: "Яркость"
        case .lookColour: "Цвет"
        case .lookDensity: "Плотность"
        case .lookTextSize: "Размер текста"
        case .densityCompact: "Плотно"
        case .densityNormal: "Обычно"
        case .densityCozy: "Просторно"
        case .lookLanguage: "Язык"
        case .languageSystem: "Системный"
        case .lookNameThisLook: "Название стиля"
        case .styleGlass: "Стекло"
        case .styleSolid: "Плотный"
        case .styleSmoke: "Дым"
        case .styleGhost: "Призрак"
        case .styleGlassSummary: "Матовое стекло"
        case .styleSolidSummary: "Читается везде"
        case .styleSmokeSummary: "Рассеянный"
        case .styleGhostSummary: "Почти прозрачный"
        case .appearanceAutomatic: "Как в системе"
        case .appearanceLight: "Светлое"
        case .appearanceDark: "Тёмное"
        case .lookAppearance: "Оформление"
        case .lookStyle: "Стиль"
        case .lookOwnStyle: "Свой"
        case .lookOwnStyleSummary: "Не сохранён"
        case .lookSaveStyle: "Сохранить свой"
        case .lookSaveStyleAction: "Сохранить стиль…"
        case .lookFineTuning: "Тонкая настройка"
        case .lookFineTuningSummary: "Стекло, заливка, цвета"
        case .lookByState: "По состояниям панели"
        case .lookByStateSame: "Сейчас одинаково"
        case .lookByStateDiffers: "Есть отличия"
        case .lookSampleDay: "Когда Mac светлый"
        case .lookSampleEvening: "Когда Mac тёмный"
        case .lookVariantHintLight: "когда в «Оформлении» выбрано «Светлое» или Mac светлый"
        case .lookVariantHintDark: "когда в «Оформлении» выбрано «Тёмное» или Mac тёмный"
        case .lookByClock: "Менять по часам, а не вместе с Mac"
        case .lookByClockOnlyAutomatic: "Работает, когда в «Оформлении» выбрано «Как в системе»."
        case .lookStyleIs(let name): "Стиль: \(name)"
        case .lookByClockCaption(let light, let dark): "По часам: светлое с \(light):00, тёмное с \(dark):00"

        case .sampleTitle: "Диск"
        case .sampleChip: "78 ГБ свободно"
        case .sampleBody: "системный том · из 460 ГБ"
        case .sampleFooter: "проверено минуту назад"

        // Встроенные виды
        // Чем выбирается вид
        // Плагины
        case .pluginsInstalled: "Установленные"
        case .pluginsOpenFolder: "Открыть папку"
        case .pluginsLookAgain: "Искать заново"
        case .pluginsNothingInstalled:
            "Пока ничего не установлено. uDeck ничего не показывает сам — всё в панели приходит из плагинов."
        case .pluginsStaleness(let seconds, let multiplier):
            "Карточка без собственного срока считается свежей \(seconds) с, потом тускнеет, а после \(multiplier)× от него её значения скрываются совсем."
        case .pluginEnabled: "Включён"
        case .pluginsTabCatalogue: "Каталог"
        case .pluginsTabSources: "Источники"
        case .pluginsTabDevelopers: "Для разработчиков"
        case .pluginsAboutInstalled: "Что стоит у тебя, что ему разрешено, прежние версии и удаление"
        case .pluginsAboutCatalogue: "Плагины из официального каталога и твоих источников: установить и обновить"
        case .pluginsAboutSources: "Откуда ещё брать плагины: твои репозитории на GitHub и GitLab"
        case .pluginsAboutDevelopers: "Свои плагины: подключить папку, журнал запусков, команды"
        case .pluginsUpdatesOnTab(let count): "обновлений: \(count)"
        case .pluginStatusFolderGone: "Нет папки"
        case .pluginStatusWontLoad: "Не загружается"
        case .pluginStatusAsksPermission: "Ждёт разрешения"
        case .pluginStatusDeclined: "Запрещён"
        case .pluginStatusOff: "Выключен"
        case .pluginStatusFailed: "Сбой при запуске"
        case .pluginStatusUpdate(let version): version.map { "Есть \($0)" } ?? "Есть обновление"
        case .pluginStatusRuns: "Включён"
        case .pluginShowInFinder: "Показать в Finder"
        case .catalogueUpdateAll(let count): "Обновить все (\(count))"
        case .catalogueUpdateAllLeft(let names): "Не обновлены — у каждого сначала предупреждение, на его строке: \(names)"
        case .pluginSettings: "Настройки"
        case .pluginSettingsGeneral: "Общие"
        case .sectionAllPlugins: "Все плагины"
        case .pluginAboutPart: "О плагине"
        case .pluginMoreActions: "Ещё"
        case .pluginOpenPage: "Настроить"
        case .menuPanelDefaults: "По умолчанию…"
        case .sidePinned: "Закреплённые"
        case .menuPanelPin: "Закрепить рядом с полем"
        case .menuPanelUnpin: "Убрать из-под поля"
        case .pluginSettingsPreview: "Как это выглядит"
        case .pluginSettingsPreviewWaits: "Плагин покажет, как это выглядит, когда запущен"
        case .pluginEverySeconds(let seconds): "каждые \(seconds) с"
        case .pluginLastFailure(let reason): "Последний сбой: \(self(.failureReason(reason)))"
        case .failureReason(let reason): Self.failure(reason, say: self)
        case .pluginLastRun(let at, let reason, let duration, let result):
            "Последний запуск \(at), \(Self.why(reason)), \(Self.seconds(duration, places: 2)) с: " + {
                switch result {
                case .card: "карточка"
                case .lateCard(let failure): "карточка и сбой: \(self(.failureReason(failure)))"
                case .failure(let failure): "сбой: \(self(.failureReason(failure)))"
                }
            }()
        case .pluginStandardErrorEnd: "Конец его stderr:"
        case .pluginStandardErrorNothing: "В stderr ничего."
        case .pluginStandardErrorBefore(let bytes): "(до того, что сохранил uDeck, было ещё \(bytes) Б)"
        case .permissionsAsksNothing: "Ничего не просит"
        case .permissionsAsksTo: "Этот плагин просит:"
        case .permissionsDeclared: "Заявлено"
        case .permissionsDeclaredHelp:
            "uDeck показывает это и не запустит плагин без вашего согласия, но удержать уже запущенную программу он не может — см. документацию по плагинам."
        case .permissionsPluginAsksTo(let name): "\(name) просит:"
        case .permissionsAsksNothingUnverified(let name): "\(name) ничего не просит, но его код не проверен"
        case .permissionsFolderUnreadable(let name): "uDeck не смог прочитать все файлы в папке \(name), поэтому не запускает его"
        case .permissionsUnverifiedSource(let ref, let repository, let changedHere):
            "Этот код никто не проверял: он из \(Self.lineFrom(ref)) репозитория \(repository)"
                + (changedHere ? " и после установки изменён на этом Mac" : "")
                + ", а не из того, что репозиторий влил. uDeck спросит снова, как только он изменится."
        case .permissionsUntrustedSource(let address, let changedHere):
            "Этот код никто не проверял: он из основной ветки \(address) — источника, которому вы не доверяли"
                + (changedHere ? ", и после установки изменён на этом Mac" : "")
                + ". uDeck спросит снова, когда он изменится."
        case .permissionsTrustedSource(let name, let address, let changedHere):
            "Этот код из основной ветки \(address) — источника, которому вы доверяете как \(name). uDeck его не читает: ручается тот, кто может вливать в \(address)."
                + (changedHere ? " После установки он изменён на этом Mac, и за это изменение никто не ручается." : "")
        case .permissionsSourceUnknown:
            "uDeck не может прочитать ~/.udeck/installed.json, поэтому неизвестно, откуда этот код: о нём спрашивают по тому, что он есть, и снова — как только он изменится."
        case .permissionsUnsandboxed:
            "uDeck запускает этот плагин от вашего имени, без песочницы. Разрешить — значит согласиться запустить эту программу; отказать — значит uDeck её никогда не запустит."
        case .permissionsAllowAndRun: "Разрешить и запустить"
        case .permissionsTrustUpdates(let name): "Доверять обновлениям \(name), пока права те же"
        case .permissionsTrustUpdatesHelp:
            "Обновление из того же места, которое не просит большего, запустится без вопроса. Если попросит больше, uDeck спросит."

        // Плагины из репозитория
        case .pluginsOfficialCatalogue: "Официальный каталог"
        case .pluginsOfficialCatalogueHelp(let source):
            "uDeck читает список плагинов в \(source) через несколько секунд после запуска, раз в день, при открытии этой панели, если списку больше часа, и по кнопке «Проверить» — список и манифест каждого плагина, а для плагина, установленного из ветки или запроса на слияние, ещё и где сейчас эта ветка или запрос — ветку форка спрашивают у самого форка — и, если они сдвинулись, их список файлов, манифест этого плагина там и одно сравнение с установленным. Файлы плагина скачиваются, когда вы нажимаете «Установить» и когда проверенный плагин обновляется сам. Если выключить, uDeck не делает запросов к официальному репозиторию; добавленные вами источники читаются, пока вы их не удалите; установленное продолжает работать."
        case .catalogueCheckNow: "Проверить"
        case .catalogueChecked(let source, let time): "\(source) · проверено в \(time)"
        case .catalogueNeverRead(let source): "\(source) · ещё не прочитан"
        case .catalogueReading: "Читаю каталог…"
        case .catalogueOff:
            "Официальный каталог выключен: uDeck не делает запросов к официальному репозиторию, а для «Установить по ссылке…» и к его форкам, и не ищет обновлений установленного из них. Добавленные вами источники по-прежнему читаются; установленные плагины продолжают работать."
        case .catalogueEmpty: "В репозитории пока нет плагинов."
        case .catalogueUpdatesWaiting(let count): "Ждут обновления: \(count)"
        case .catalogueUpdatesByThemselves: "Обновлять проверенные и доверенные плагины самостоятельно"
        case .catalogueUpdatesByThemselvesHelp:
            "После каждого чтения его каталога проверенный плагин или плагин из основной ветки источника, которому вы доверяете, чья новая версия просит ровно то же, что и нынешняя, обновляется без нажатия: его окно остаётся на месте, ваше решение о разрешениях тоже. Новая версия, которая просит другие разрешения, плагин, который вы изменили или куда положили свой файл, и плагин, оставленный на прежней версии, ждут здесь, пока вы не нажмёте «Обновить»."
        case .catalogueLimited(let readAt, let until):
            "GitHub без входа разрешает 60 запросов в час с одного адреса, и они израсходованы — uDeck или чем-то ещё на этом же подключении. "
                + (readAt.map { "Список ниже — на \($0); " } ?? "")
                + "uDeck посмотрит снова после \(until)."
        case .catalogueRawLimited(let until):
            "Файловый сервер GitHub попросил подождать; до \(until) файлы с него не скачиваются."
        case .catalogueUnreachable(let reason, let readAt, let host):
            "Не удалось связаться с \(host): \(reason)." + (readAt.map { " Список ниже — на \($0)." } ?? "")
        case .catalogueNotFound(let source): "\(source) не найден или закрыт."
        case .catalogueNotARepository(let source, let branch):
            "\(source) — не репозиторий плагинов uDeck: в корне \(branch) нет udeck-plugins.json."
        case .catalogueFutureFormat(let declared):
            "Этот репозиторий в формате \(declared); этот uDeck читает формат \(RepositoryPassport.supportedFormat). Обновите uDeck."
        case .catalogueInvalidPassport(let source, let reason):
            "udeck-plugins.json в \(source) uDeck прочитать не может: \(reason)."
        case .catalogueRefused(let status, let host): "\(host) отказал в запросе (HTTP \(status))."
        case .catalogueBadAnswer(let reason, let host): "\(host) ответил так, что uDeck не понял ответа: \(reason)."
        case .catalogueArrivedDifferent(let path, let expected, let got):
            "\(path) пришёл не таким, как его перечисляет репозиторий (ожидался \(expected), пришёл \(got))."
        case .catalogueVerified: "Проверен"
        case .catalogueSize(let files, let size): "файлов: \(files) · \(size)"
        case .catalogueFiles(let files): "файлов: \(files)"
        case .catalogueAsksTo(let list): "Просит \(list)"
        case .catalogueInstall: "Установить"
        case .catalogueUpdate: "Обновить"
        case .catalogueReplace: "Заменить…"
        case .catalogueInstalled: "Установлен"
        case .catalogueAvailable(let version): "Доступна \(version)"
        case .catalogueChangedStill(let version): "Изменён в репозитории, всё ещё \(version)"
        case .catalogueAsksDifferently: "просит другие разрешения"
        case .catalogueRepositoryNowHas(let version): "В репозитории теперь \(version)"
        case .catalogueSwitchTo(let version): "Перейти на \(version)"
        case .catalogueUpdateNeedsAPI(let version, let api): "\(version) нужен uDeck новее (api \(api))"
        case .catalogueUpdateNeedsUDeck(let version, let required): "\(version) нужен uDeck \(required)"
        case .catalogueUpdateCannotInstall(let version): "\(version) здесь не установить"
        case .catalogueGone: "Больше нет в репозитории"
        case .catalogueOwnFolder(let id): "Установлена ваша собственная папка \(id)"
        case .catalogueMissing(let id, let path): "\(id) нет в \(path)"
        case .catalogueReinstall(let version): "Переустановить \(version)"
        case .catalogueDetails: "Подробности"
        case .catalogueWhatChanged: "Что изменилось"
        case .catalogueOpenOn(let host): "Открыть на \(host)"
        case .catalogueEarlierVersions: "Прежние версии…"
        case .catalogueBackTo(let version): "Вернуть \(version)"
        case .catalogueRemove: "Удалить"
        case .catalogueWorking: "Выполняется…"
        case .catalogueReplaceConfirm(let id, let path):
            "В \(path) лежит ваша собственная папка \(id). Установка переместит её в Корзину и поставит на её место \(id) из репозитория."
        case .catalogueReplaceLinkConfirm(let id, let target):
            "\(id) здесь — ссылка на \(target). Установка уберёт ссылку — папка, куда она ведёт, останется ровно как есть — и поставит на её место \(id) из репозитория."
        case .catalogueUpdateOverChanges(let id, let version):
            "Ваши изменения в \(id) будут перемещены в Корзину и заменены версией \(version)."
        case .catalogueRemoveConfirm(let id):
            "Удалить \(id)? Его папка и кэш удаляются, а вместе с ними уходят ваше решение о разрешениях, его настройки и все его окна на всех вкладках."
        case .catalogueRemoveOwnConfirm(let id):
            "Удалить \(id)? Его папка переместится в Корзину — возможно, это ваша единственная копия, — а кэш, решение о разрешениях, настройки и все его окна уйдут."
        case .catalogueRemoveLinkConfirm(let id, let target):
            "Убрать ссылку \(id)? Уйдёт только ссылка: папка, куда она ведёт, \(target), останется ровно как есть. Вместе со ссылкой уйдёт то, что uDeck хранил о плагине, — кэш и лог запусков, ваше решение о разрешениях, его настройки и все его окна."
        case .catalogueSwitchConfirm(let id, let from, let to, let toTrash):
            (toTrash
                ? "Сейчас \(id) — \(Self.copy(from)), и в ней есть ваши изменения. Ваши изменения в \(id) будут перемещены в Корзину, а на её место встанет \(Self.copy(to)). "
                : "Сейчас \(id) — \(Self.copy(from)). На её место встанет \(Self.copy(to)). ") + Self.staysAfterSwitching(to: to)
        case .catalogueLinkedHere(let id): "\(id) подключён здесь ссылкой на вашу папку"
        case .catalogueInstalledUnverified(let ref, let fork): "Здесь установлен из \(Self.lineFrom(ref, fork: fork)): не проверен"
        case .catalogueInstalledFromSource(let address): "Здесь установлен из \(address): не проверен"
        case .catalogueInstalledFromTrustedSource(let address, let name): "Здесь установлен из \(address): доверенный источник \(name)"
        case .catalogueInstalledFromElsewhere(let copy): "Здесь установлена \(Self.copy(copy))"
        case .catalogueInstallFromHere: "Установить отсюда…"
        case .catalogueSwitchToVerified(let version): "Перейти на проверенную \(version)"
        case .catalogueMergedDiffers: "влит, и проверенная версия отличается"
        case .catalogueClosedUnmerged: "закрыт без слияния"
        case .catalogueRefusal(let refusal): Self.refusal(refusal)
        case .catalogueFileUnreachable(let path, let reason):
            "\(path) не удалось скачать: \(reason); ничего не установлено."
        case .catalogueTookTooLong: "Установка шла дольше пяти минут и была остановлена; ничего не установлено."
        case .catalogueCannotWrite(let reason): "uDeck не смог записать на диск: \(reason)"
        case .catalogueStillRunning(let id):
            "То, что запустил \(id), не завершилось, поэтому его папка осталась как была. Попробуйте ещё раз через минуту."
        case .catalogueRecordsBroken(let reason):
            "~/.udeck/installed.json не читается, поэтому uDeck ничего не устанавливает, не обновляет и не удаляет, пока это не исправлено: \(reason)"
        case .pluginMarkVerified: "Проверен"
        case .pluginMarkUnverified: "Не проверен"
        case .pluginMarkTrusted(let name): "Доверенный источник: \(name)"
        case .pluginMarkOwnFolder: "Ваша собственная папка"
        case .pluginMarkModified: "Изменён на этом Mac"
        case .pluginMarkMissing: "Папки нет"
        case .pluginFrom(let source, let commit): "Из \(source), коммит \(commit)"
        case .pluginFromPullRequest(let number, let commit): "запрос на слияние #\(number), коммит \(commit)"
        case .pluginFromBranch(let name, let commit, let fork): "ветка \(name)\(Self.of(fork)), коммит \(commit)"
        case .pluginPullRequestMergedDiffers(let number):
            "Запрос на слияние #\(number) влит, и проверенная версия отличается — обновить"
        case .pluginPullRequestMergedNothingOffered(let number):
            "Запрос на слияние #\(number) влит; проверенной версии здесь не предлагается, плагин продолжает работать"
        case .pluginPullRequestClosed(let number):
            "Запрос на слияние #\(number) закрыт без слияния; плагин продолжает работать"
        case .pluginRefAvailable(let ref, let version, let fork): "В \(Self.lineIn(ref, fork: fork)) доступна \(version)"
        case .pluginRefChangedStill(let ref, let version, let fork):
            "Изменён в \(Self.lineIn(ref, fork: fork)), всё ещё \(version)"
        case .pluginRefNowHas(let ref, let version, let fork): "В \(Self.lineIn(ref, fork: fork)) теперь \(version)"
        case .pluginRefGone(let ref, let id, let fork):
            "\(id) больше нет в \(Self.lineIn(ref, fork: fork)); плагин продолжает работать"
        case .pluginRefRewritten(let ref, let fork):
            "История \(Self.lineFrom(ref, fork: fork)) переписана: новый последний коммит не продолжает установленный"
        case .pluginBranchGone(let name, let fork): "Ветки \(name)\(Self.of(fork)) больше нет; плагин продолжает работать"
        case .pluginRefNotCheckedSince(let ref, let at, let fork):
            "\(Self.line(ref, capitalised: true, fork: fork)) не \(ref.kind == PluginRef.branchKind ? "проверялась" : "проверялся") с \(at)"
        case .pluginPinned: "Оставлен на этой версии — о новых всё равно сообщается"
        case .pluginUpdatedByItself(let date): "Обновился сам \(date)"
        case .pluginUpdateByItselfFailed(let version):
            "Самостоятельно обновиться до \(version) не вышло; uDeck попробует снова после следующего чтения каталога."
        case .pluginMarkLinked: "Связанная папка"
        case .pluginLinkedTo(let path): "Ссылка на \(path): uDeck запускает плагин оттуда"
        case .pluginLinkNotFollowed(let destination): "Ссылка на \(destination), по которой uDeck не идёт"
        case .linkFolder: "Связать папку…"
        case .linkFolderPanelMessage:
            "Выберите папку плагина — ту, где лежит manifest.json. uDeck подключит её ссылкой и будет запускать прямо оттуда."
        case .linkFolderLink: "Связать"
        case .linkFolderLinked(let id, let target): "\(id) связан с \(target)."
        case .linkFolderAlready(let id, let target): "\(id) уже связан с \(target)."
        case .linkFolderOverInstalled(let id, let source, let folder, let toTrash):
            toTrash
                ? "\(id) установлен из \(source), и в его копии есть ваши изменения. Если связать на его месте \(folder), эта копия переместится в Корзину; его окна, настройки и ваше решение о разрешениях останутся."
                : "\(id) установлен из \(source). Если связать на его месте \(folder), установленная копия удалится — это ровно то, что ставил uDeck, — а его окна, настройки и ваше решение о разрешениях останутся."
        case .linkFolderOverOwn(let id, let path, let folder, let toTrash):
            toTrash
                ? "В \(path) лежит ваша собственная папка \(id). Если связать на её месте \(folder), она переместится в Корзину."
                : "В \(path) лежит папка \(id). Если связать на её месте \(folder), она удалится."
        case .linkFolderOverLink(let id, let destination, let folder):
            "\(id) сейчас — ссылка на \(destination). Связывание направит её на \(folder); папка, куда она ведёт сейчас, останется ровно как есть."
        case .linkFolderRefused(let refusal): Self.linkRefusal(refusal)
        case .linkInstall: "Установить по ссылке…"
        case .linkHelp(let official):
            "Вставьте ссылку на запрос на слияние или на ветку \(official) либо на ветку его форка. uDeck спросит о ней GitHub и покажет плагины, которые там не такие, как в каталоге, — новые или изменённые. Их никто не проверял."
        case .linkField: "github.com/…/pull/3 или …/tree/ветка"
        case .linkLookUp: "Найти"
        case .linkReading: "Спрашиваю GitHub…"
        case .linkClose: "Закрыть"
        case .linkOff:
            "Официальный каталог выключен, и uDeck не делает запросов к официальному репозиторию, а для ссылки и к его форкам: включите его, чтобы установить по ссылке."
        case .linkRefused(let refusal, let official): Self.linkRefusal(refusal, official: official)
        case .linkNotFound(let link, let official):
            switch link {
            case .pullRequest(let number): "В \(official) нет запроса на слияние #\(number)."
            case .branch(let name, _): "В \(official) нет ветки \(name) — возможно, её удалили."
            case .forkBranch(let repository, let name, _): "В \(repository) нет ветки \(name) — возможно, её удалили."
            case .forkRepository(let repository): "Репозиторий \(repository) не найден — или он закрытый."
            default: "В \(official) по этой ссылке ничего нет."
            }
        case .linkIsTheCatalogue(let official, let plugin):
            plugin.map { "Это \($0) в основной ветке \(official): он есть в каталоге ниже, проверенный." }
                ?? "Это основная ветка \(official): её плагины — каталог ниже, проверенные."
        case .linkHead(let ref, let commit, let fork): "\(Self.line(ref, capitalised: true, fork: fork)), коммит \(commit)"
        case .linkPullRequestMerged:
            "Этот запрос на слияние влит. Ниже — его последний коммит в том виде, в каком его предлагали; то, что репозиторий влил, есть в каталоге."
        case .catalogueCommitGone(let commit, let host):
            "Коммита \(commit) больше нет на \(host) — возможно, историю, где он был, переписали, — поэтому из него ничего не установить; ничего не изменено."
        case .linkPullRequestMergedElsewhere(let base):
            "Этот запрос на слияние влит в \(base), а не в основную ветку: ниже — его последний коммит, и ничего из него не проверено."
        case .linkPullRequestClosed: "Этот запрос на слияние закрыт без слияния."
        case .linkNothingDiffers(let ref, let plugin, let fork):
            plugin.map { "\($0) из \(Self.lineFrom(ref, fork: fork)) такой же, как в каталоге: устанавливать отсюда нечего." }
                ?? "Все плагины из \(Self.lineFrom(ref, fork: fork)) такие же, как в каталоге: устанавливать отсюда нечего."
        case .linkPluginNotThere(let ref, let plugin, let fork):
            "В файлах \(Self.lineFrom(ref, fork: fork)) нет plugins/\(plugin): устанавливать отсюда нечего."
        case .linkUnverifiedNote:
            "То, что здесь перечислено, никто не проверял: это не то, что репозиторий влил. Плагин, установленный отсюда, спросит перед запуском — даже если ничего не просит — и снова, как только его код изменится."

        // Свои источники
        case .linkNotAForkAddAsASource(let repository, let official):
            "\(repository) — не форк \(official). Чтобы ставить из него, добавьте его как отдельный источник."
        case .linkAddAsASource: "Добавить как источник…"
        case .linkNotGitHubAddAsASource(let host, _): "\(host) — не GitHub. Проект GitLab можно добавить как отдельный источник."
        case .sourceLinkRefused(let refusal, let official): Self.sourceLinkRefusal(refusal, official: official)
        case .sourcesBroken(let broken): Self.sourcesBroken(broken)
        case .sourceSkipped(let skipped): Self.sourceSkipped(skipped)
        case .sourceIDTaken(let name):
            "uDeck не может добавить этот источник: его идентификатор совпал бы с идентификатором \(name)."
        case .sourceNotFound(let address):
            "\(address) не найден или закрыт. Если он закрытый, uDeck нужен токен для него: «Токен…»."
        case .sourceTokenNotFound(let address):
            "С токеном \(address) не найден: токен может не давать к нему доступа, или репозитория больше нет."
        case .sourceTokenRejected(let host, let address):
            "\(host) не принял токен для \(address): он неверный, истёк или отозван. uDeck больше ничего с ним не отправляет; вставьте новый в «Токен…»."
        case .sourceTokenScope(let address, let host, let scope):
            "Токену для \(address) не хватает прав: \(host) требует токен с правом \(scope)."
        case .sourceTokenRefused(let host, let address, let status):
            "\(host) отказал токену для \(address) (HTTP \(status))."
        case .sourceMoved(let address):
            "\(address) сообщает, что переехал. uDeck не передаёт токен по другому адресу: удалите этот источник и добавьте его по новому адресу."
        case .sourceTokenLimited(let address, let readAt, let until):
            "Часовой лимит GitHub для токена \(address) исчерпан. "
                + (readAt.map { "Список ниже — на \($0); " } ?? "")
                + "uDeck посмотрит снова после \(until)."
        case .sourceKeychainUnavailable(let address, let reason):
            "uDeck не смог прочитать токен для \(address) из Связки ключей (\(reason)). Он не обратится к Связке ключей снова, пока вы не нажмёте «Проверить» или «Токен…» либо не перезапустите uDeck. Разрешите uDeck доступ, когда macOS спросит, или вставьте токен заново в «Токен…»."
        case .sourceTokenUnbound(let address, let origin):
            "Токен для \(address) проверялся с \(origin ?? "другим адресом"), а источник теперь указывает в другое место, поэтому uDeck его не отправляет. Если новый адрес верный, вставьте токен заново в «Токен…»."
        case .sourceTokenMissing(let address):
            "\(address) читается с токеном, а uDeck не хранит для него ни одного, поэтому ничего не отправлено. Вставьте токен заново в «Токен…» или забудьте его там, чтобы читать источник без токена."
        case .sourceTokenWithdrawn(let address):
            "Токен для \(address) отозван, пока использовался, поэтому с ним больше ничего не отправлено."
        case .sourceTokenWrongProvider(let host, let looksLikeGitHub):
            looksLikeGitHub ? "Это похоже на токен GitHub, а \(host) — GitLab: uDeck его не отправил."
                : "Это похоже на токен GitLab, а \(host) — GitHub: uDeck его не отправил."
        case .sourceTokenClipboardCleared: "Токен убран из буфера обмена."
        case .sourceTokenWriteScope:
            "У этого классического токена есть право repo: он может и писать во все доступные вам репозитории. uDeck только читает; безопаснее детальный токен (fine-grained) с правом Contents только на чтение."
        case .sourceTokenCollaborator(let owner, let repository, let signIn):
            "Детальный токен (fine-grained) читает только репозитории вашего аккаунта и организаций, в которых вы состоите. Если в \(owner)/\(repository) вы лишь соавтор, "
                + (signIn ? "войдите через GitHub, когда \(owner) установит приложение uDeck, или используйте классический токен — он может и писать."
                    : "используйте классический токен — он может и писать.")
        case .sourceTokenChooseRepository(let owner, let repository):
            "На странице выберите Only select repositories → \(repository) и проверьте, что владелец ресурса — \(owner)."
        case .sourceTokenGitLabScopeHelp:
            "read_api даёт токену читать все ваши проекты; на своём GitLab токен доступа проекта (Settings → Access tokens проекта, роль Reporter, право read_api) читает только этот проект."
        case .sourceToken: "Токен…"
        case .sourceMakeToken(let host): "Создать токен на \(host)"
        case .sourceLookUpWithToken: "Проверить с токеном"
        case .sourceTokenField: "Вставьте токен"
        case .sourceForgetToken: "Забыть токен"
        case .sourceSignIn(let provider): provider == SourceLink.gitlab ? "Войти через GitLab" : "Войти через GitHub"
        case .sourceSignInEnterCode(let host): "Введите этот код на \(host). uDeck проверит сам и продолжит, как только вы это сделаете."
        case .sourceSignInCopyAndOpen(let page): "Скопировать код и открыть \(page)"
        case .sourceSignInExpired: "Код истёк; начните заново."
        case .sourceSignInDeclined: "Вход отклонён."
        case .sourceSignedOut(let host): "Вход в \(host) завершён: войдите снова."
        case .sourceSignInAppNotInstalled(let owner, let repository):
            "Вход выполнен, но приложение uDeck не установлено у \(owner), поэтому \(repository) ему недоступен. Установите его у \(owner), выбрав \(repository)."
        case .sourceSignInInstallApp(let owner): "Установить приложение uDeck у \(owner)…"
        case .sourceSignInApplicationField(let host): "ID приложения на \(host)"
        case .sourceSignInApplicationHelp(let host):
            "Чтобы войти в \(host), uDeck нужно приложение, зарегистрированное там: не конфиденциальное, с правом read_api — вами (User settings → Applications) или администратором. Вставьте сюда его Application ID."
        case .sourceSignInRefused(let host, let status, let code):
            "\(host) отказал во входе (HTTP \(status)\(code.map { ", \($0)" } ?? ""))."
        case .sourceSignInRedirected(let host, let status):
            "\(host) ответил на вход перенаправлением (HTTP \(status)); с секретом uDeck по перенаправлениям не ходит."
        case .sourceSignInBadAnswer(let host, let status, let field):
            "\(host) ответил на вход так, что uDeck не понял ответа (HTTP \(status), нет \(field))."
        case .sourceSignInLookUpAgain: "Проверить снова"
        case .sourceSignOut: "Выйти"
        case .sourceSignedIn(let host): "Вход в \(host) выполнен."
        case .sourceNoLongerAdded(let address): "Из \(address) — источник больше не добавлен"
        case .sourceRemoveConfirm(let name, let address):
            "Удалить \(name) (\(address))? uDeck перестанет его читать и забудет его токен. Установленное из него останется и продолжит работать; если вы ему доверяли, эти плагины станут непроверенными и спросят снова перед следующим запуском, а обновить или переустановить их нельзя, пока источник не добавлен снова."
        case .catalogueNotASourceAnyMore(let address): "\(address) больше не источник"
        case .catalogueOfficialRepositoryChanged:
            "Адрес официального каталога теперь принадлежит другому репозиторию. uDeck перестал его читать, и ничего не обновляется само; установленные плагины продолжают работать."
        case .sourcesAdd: "Добавить источник…"
        case .sourcesAddField: "github.com/владелец/репозиторий или gitlab.com/группа/проект"
        case .sourcesAddConfirm: "Добавить"
        case .sourcesAsking(let host): "Спрашиваю \(host)…"
        case .sourceNotTrusted:
            "Без доверия: за эти плагины никто не ручается — каждый спрашивает снова, когда меняется его код."
        case .sourceRemove: "Удалить…"
        case .sourceTrust: "Доверять…"
        case .sourceTrustConfirm(let name, let address):
            "Доверять \(name) (\(address))? Плагины из его основной ветки получат отметку «Доверенный источник», будут сохранять ваше решение о разрешениях для каждой версии и обновляться сами, как проверенные, если не просят нового. Те, что ничего не просят, запускаются сразу после установки, без вопроса. uDeck их код не читает: ручается тот, кто может вливать в \(address)."
        case .sourceTrustConfirmButton: "Доверять"
        case .sourceStopTrusting: "Перестать доверять…"
        case .sourceStopTrustingConfirm(let name):
            "Перестать доверять \(name)? Его плагины станут непроверенными и спросят снова перед следующим запуском, если только вы уже не разрешали именно этот их код."
        case .sourceStopTrustingConfirmButton: "Перестать доверять"
        case .sourcesTestBuild(let host, let base): "Тестовая сборка: \(host) читается с \(base)."
        case .sourceGitLabLimited(let host, let readAt, let until, let anonymousGitLabCom):
            "\(host) попросил uDeck подождать: лимит запросов с этой сети или для этого токена исчерпан. "
                + (readAt.map { "Список ниже — на \($0); " } ?? "")
                + "uDeck посмотрит снова после \(until)."
                + (anonymousGitLabCom ? " Без токена gitlab.com разрешает с одной сети лишь несколько запросов в час; с токеном лимит выше." : "")
        case .sourceNotGitLab(let host):
            "\(host) не ответил как GitLab. uDeck читает источники на github.com и на GitLab — gitlab.com или собственном."
        case .sourceAlreadyAdded(let name, let address):
            name == address ? "\(address) уже добавлен." : "\(name) (\(address)) уже добавлен."
        case .sourceBranchNotYet:
            "Установка из ветки или запроса на слияние источника пока невозможна; добавьте проект и ставьте из его основной ветки."
        case .runLogSwitch: "Вести лог запусков связанных папок"
        case .runLogHelp(let path):
            "Каждый запуск связанного плагина — когда, почему, чем кончился, сколько шёл, конец его stderr — пишется в \(path)/<id>.log, не больше 2 МБ на плагин. Остальные плагины помнят только последний запуск, и только в памяти."
        case .runLogShow: "Показать логи"
        case .searchPathTitle: "Где искать команды"
        case .searchPathHelp:
            "Команду без пути (python3) uDeck ищет в этих папках по порядку. PATH из терминала он не берёт. Изменение действует со следующего запуска, перезапускать ничего не нужно."
        case .searchPathAdd: "Добавить папку…"
        case .searchPathPanelMessage: "Выберите папку, в которой uDeck будет искать команды."
        case .searchPathPanelAdd: "Добавить"
        case .searchPathRemove: "Убрать папку"
        case .searchPathKeepOne: "Хотя бы одна папка должна остаться: без неё ни одна команда не найдётся."
        case .searchPathUp: "Выше"
        case .searchPathDown: "Ниже"
        case .searchPathRestore: "Вернуть как было"
        case .searchPathStanding(let standing):
            switch standing {
            case .lookedIn: "здесь ищет"
            case .notThere: "сейчас её нет"
            case .notAFolder: "это не папка"
            case .notAFullPath: "здесь не ищет: путь не от /"
            }
        case .commandTitle: "Команда udeck-plugin"
        case .commandInstall: "Установить команду"
        case .commandRemove: "Удалить команду"
        case .commandInstalled(let path):
            "Установлена: \(path) ведёт в копию внутри этого uDeck и обновляется вместе с ним."
        case .commandNotInstalled(let path):
            "Не установлена. «Установить команду» положит в \(path) ссылку на копию внутри uDeck — без пароля администратора — и она будет обновляться вместе с uDeck."
        case .commandOtherCopy(let path, let target):
            "\(path) ведёт в другую копию uDeck: \(target). «Установить команду» направит её на эту."
        case .commandForeign(let path, let what):
            "\(path) уже есть, и это не uDeck — " + {
                switch what {
                case .file: "файл"
                case .folder: "папка"
                case .link(let destination): "ссылка на \(destination)"
                }
            }() + ". uDeck его не трогает; чтобы установить команду, уберите его."
        case .commandNoHelper:
            "В этой копии uDeck нет команды — это сборка для разработки. Она есть в приложении, которое собирает Scripts/make-app.sh."
        case .commandNotLasting(let place):
            switch place {
            case .lasting: "Этот uDeck остаётся там, где лежит."
            case .translocated:
                "macOS запустил этот uDeck из временной копии — его открыли прямо там, куда он скачался, — и ссылка на его команду перестанет куда-либо вести, как только uDeck закроется. Сначала перенесите uDeck в Программы, откройте его оттуда и тогда установите команду."
            case .diskImage(let volume):
                "Этот uDeck запущен с образа диска \(volume), и ссылка на его команду перестанет куда-либо вести, когда образ извлекут. Сначала перенесите uDeck в Программы, откройте его оттуда и тогда установите команду."
            }
        case .commandOnPath(let folder): "Ваша оболочка ищет в \(folder): наберите udeck-plugin в новом окне терминала."
        case .commandNotOnPath(let folder, let shell, let file):
            "Ваша оболочка (\(shell)) не ищет в \(folder). Допишите эту строку в \(file) и откройте новое окно терминала:"
        case .commandPathUnknown(let folder): "Не удалось понять, ищет ли ваша оболочка в \(folder)."
        case .commandCouldNot(let reason): "Не получилось: \(reason)"
        case .historyTitle(let name): "Прежние версии \(name)"
        case .historyReading: "Читаю историю плагина…"
        case .historyNone: "В истории нет версий этого плагина."
        case .historyInstalledMark: "Установлена"
        case .historyInstall: "Установить эту версию"
        case .historyFailed: "Историю прочитать не удалось:"
        case .windowNotInPluginsFolder(let id, let path): "\(id) нет в \(path)"
        case .windowWillNotRun(let id): "\(id) не запустится:"
        case .windowReinstall: "Переустановить"
        // Копия своего источника не говорит своей отметки перед той, что говорит фраза.
        case .windowReinstallBrings(.sourceDefault(let version, let address, let trustedName?)):
            "«Переустановить» вернёт: версия \(version) из \(address), доверенный источник \(trustedName)."
        case .windowReinstallBrings(.sourceDefault(let version, let address, nil)):
            "«Переустановить» вернёт: версия \(version) из \(address). Этот код никто не проверял."
        case .windowReinstallBrings(let copy): "«Переустановить» вернёт: \(Self.copy(copy)). Этот код никто не проверял."

        // Что плагин может попросить
        case .capabilityRead(let glob): "читать файлы по маске \(glob)"
        case .capabilityWrite(let glob): "писать файлы по маске \(glob)"
        case .capabilityExec(let command): "запускать \(command)"
        case .capabilityNetwork(let host): "обращаться к \(host) по сети"
        case .capabilityScreen: "видеть список запущенных приложений и переключаться между ними"
        case .capabilitySecret(let name): "секрет «\(name)» (uDeck пока секретов не выдаёт)"

        // О программе
        case .aboutTitle: "uDeck"
        case .aboutTagline: "Панель у верхнего края экрана. Всё в ней — плагины."
        case .aboutVersion(let version): "Версия \(version)"
        case .aboutCheckForUpdates: "Проверить обновления"
        case .aboutThisBuild: "Эта сборка"
        case .aboutNotSigned: "Не подписана Developer ID и не заверена у Apple."
        case .aboutAdHoc:
            "Сборки подписаны ad-hoc, поэтому скачанную копию macOS при первом запуске не пустит — на macOS 15 и новее разрешите её в «Системных настройках» → «Конфиденциальность и безопасность» → «Всё равно открыть», на macOS 14 нажмите на неё с Control и выберите «Открыть». Собранной вами самостоятельно это не касается."
        case .aboutNotSandboxed: "Без песочницы, и иначе нельзя: плагины запускают команды."
        case .aboutReadPermissions:
            "Прочитайте раздел о разрешениях в документации по плагинам, прежде чем ставить чужой плагин."
        case .generalStartup: "Вход"
        case .generalOpenAtLogin: "Открывать при входе"
        case .generalOpensWhich(let path, let opens):
            opens ? "Откроется: \(path)" : "Откроется при включении: \(path)"
        case .generalNotInstalled(let path):
            "Эта копия не установлена как приложение, поэтому открывать её при входе нельзя: \(path). Соберите приложение через Scripts/make-app.sh и запускайте его."
        case .generalRecordVanished: "macOS больше не хранит эту запись."
        case .generalDidNotTake: "macOS не сохранила эту запись."
        case .generalAnotherCopy(let path):
            "На компьютере есть другая копия uDeck: \(path) — запись могла уйти к ней."
        case .generalWaitsForApproval: "macOS ждёт, что вы разрешите это в Системных настройках."
        case .generalLoginFailed(let reason): "Не получилось: \(reason)"
        case .generalOpenLoginItems: "Открыть «Объекты входа и расширения»"

        case .updatesTitle: "Обновления"
        case .updatesCheckNow: "Проверить сейчас"
        case .updatesCheckAndInstall: "Проверить и обновить"
        case .menuCheckAndInstall: "Проверить и обновить uDeck"
        case .updatesAutomatically: "Проверять обновления автоматически"
        case .updatesAutomaticallyHelp:
            "Раз в час uDeck спрашивает github.com, нет ли новой версии. Если выключить — только по кнопке «Проверить и обновить»."
        case .updatesWhenNew: "Когда выходит новая версия"
        case .updatesModeTell: "Только сообщить"
        case .updatesModeTellHelp: "Ничего не скачивается, пока вы не нажмёте «Обновить»."
        case .updatesModeDownloadAhead: "Скачать заранее и ждать «Обновить»"
        case .updatesModeDownloadAheadHelp:
            "Версия сразу скачивается и проверяется подписью; «Обновить» потом только перезапускает uDeck."
        case .updatesModeInstallByItself: "Скачать и установить самой"
        case .updatesModeInstallByItselfHelp:
            "uDeck перезапускается в новую версию, когда ничего не идёт, а панель убрана или вас нет за Mac; плагины, окна и настройки остаются."
        case .updatesNotify: "Присылать уведомление о новой версии"
        case .updatesNotifyHelp: "Одно на версию. Нажатие открывает этот раздел."
        case .updatesNotifyDenied: "Уведомления для uDeck выключены в macOS."
        case .updatesOpenNotificationSettings: "Открыть настройки уведомлений"
        case .updatesWhatsNew(let version): "Что нового в \(version)"
        case .updatesNeverChecked: "Ещё не проверялось."
        case .updatesJustChecked: "Проверено только что."
        case .updatesLastChecked(let when): "Проверено \(when)."

        case .updatesInstalled: "Установлена"
        case .updatesLatest: "Последняя"
        case .updatesChecking: "Проверяем…"
        case .updatesUpToDate: "Установлена последняя версия."
        case .updatesAvailable(let version): "Доступна версия \(version)."
        case .updatesUpdate: "Обновить"
        case .updatesDownloading: "Скачиваем…"
        case .updatesReady: "Скачано и готово."
        case .updatesFailed(let reason): "Проверка не завершилась: \(reason)"

        case .noticeFoundTitle(let version): "Вышла uDeck \(version)"
        case .noticeFoundBody: "Обновить сейчас? Скачается и перезапустится"
        case .noticeDownloadedTitle(let version): "uDeck \(version) скачана"
        case .noticeDownloadedBody: "Обновить сейчас? uDeck перезапустится за пару секунд"
        case .noticeUpdatedTitle(let version): "uDeck обновилась до \(version)"
        case .noticeUpdatedBody: "Нажмите, чтобы посмотреть, что нового"
        case .noticeUpToDateTitle(let version): "uDeck \(version) — последняя версия"
        case .noticeUpToDateBody: "Новее ничего нет"
        case .noticeLater: "Позже"
        case .noticeSend: "Отправить"

        case .menuBrokenPlugins(let count):
            {
                // 1 плагин, 2-4 плагина, 5+ плагинов — и 11-14 всегда «плагинов».
                let tail = count % 100
                let last = count % 10
                let word: String
                if (11 ... 14).contains(tail) { word = "плагинов" }
                else if last == 1 { word = "плагин" }
                else if (2 ... 4).contains(last) { word = "плагина" }
                else { word = "плагинов" }
                return "\(count) \(word) не запустится"
            }()

        case .aboutProblems: "Проблемы"

        // Панель
        case .deckNothingPlaced: "Пока ничего не размещено"
        case .deckNothingOwn: "uDeck ничего не показывает сам. Откройте его и добавьте плагин."
        case .deckClickToWork: "Нажмите мышью или клавишей, чтобы работать здесь"
        case .cardRefreshNow: "Обновить сейчас"
        case .cardRemoveFromTab: "Убрать с этой вкладки"
        case .placeShowAs: "Показывать"
        case .placeName(let place):
            switch place {
            case .card: "Карточкой"
            case .tab: "Вкладкой"
            case .window: "Окном"
            case .mini: "Мини-окном"
            }
        case .placeMiniNote: "Поверх всех"
        case .placeAway(let title, let place):
            switch place {
            case .card: title
            case .tab: "\(title) — во вкладке"
            case .window: "\(title) — в окне"
            case .mini: "\(title) — в мини-окне"
            }
        case .placeAwayNote: "Всё сейчас там. Здесь второй копии нет"
        case .placeShow(let place):
            switch place {
            case .card: "Показать"
            case .tab: "Показать вкладку"
            case .window: "Показать окно"
            case .mini: "Показать мини-окно"
            }
        case .placeBringBack(let place):
            switch place {
            case .card: "Вернуть сюда"
            case .tab: "Вернуть на доску"
            case .window, .mini: "Вернуть в панель"
            }
        case .placeShowThing(let name): "Показывать «\(name)»"
        case .placeBackToBoard: "Вернуть на доску"
        case .placeClose: "Закрыть"
        case .cardDragToMove: "Тяните, чтобы переместить это окно"
        case .cardDragToResize: "Тяните, чтобы изменить размер — по целым ячейкам"
        case .cardOwnDrawing: "СОБСТВЕННЫЙ РИСУНОК ПЛАГИНА"
        case .cardLastRunFailed(let at, let reason): "Последний запуск в \(at) упал: \(self(.failureReason(reason)))"
        case .cardShowingValuesFrom(let time): "показаны значения из \(time)"
        case .cardLastRunFailedDot: "Последний запуск упал"
        case .cardKindNotDrawn(let kind): "«\(kind)» эта версия uDeck не рисует"
        case .feedActions(let count):
            switch count % 10 {
            case 1 where count % 100 != 11: "\(count) действие"
            case 2...4 where !(12...14).contains(count % 100): "\(count) действия"
            default: "\(count) действий"
            }
        case .feedActionRunning: "работает"
        case .colorReset: "Сбросить"
        case .feedToNewest: "К последнему — и дальше следить"
        case .feedLinkOpenInEditor: "Открыть в редакторе"
        case .feedLinkQuickLook: "Быстрый просмотр"
        case .feedLinkShowInFinder: "Показать в Finder"
        case .feedLinkOpenInFinder: "Открыть в Finder"
        case .feedLinkCopyPath: "Скопировать путь"
        case .feedLinkPutInTheField: "Вставить путь в поле"
        case .feedLinkOpenInBrowser: "Открыть в моём браузере"
        case .feedLinkCopyAddress: "Скопировать адрес"
        case .feedLinkOpen: "Открыть"
        case .feedLinkOpenInWindow: "Открыть в окне uDeck"
        case .pageOpen: "Открыть"
        case .pageInBrowser: "В моём браузере"
        case .pageReload: "Обновить"
        case .pageClose: "Закрыть"
        case .pageGone: "Файла больше нет"
        case .viewerBack: "Назад"
        case .viewerForward: "Вперёд"
        case .viewerAddress: "Адрес"
        case .viewerInMyBrowser: "В моём браузере"
        case .viewerCopy: "Копировать"
        case .viewerInPreview: "В Просмотре"
        case .viewerInFinder: "В Finder"
        case .viewerOpenInApp: "Открыть"
        case .viewerCannotShow: "Этот файл uDeck не покажет"
        case .viewerZoom: "Колесо увеличивает, двойной клик — целиком"
        case .askMineTitle: "Открыть в твоём браузере?"
        case .askMineRefusesInside: "Этот сайт не даёт войти в окне внутри приложения"
        case .askMineOnce: "Только сейчас"
        case .askMineNo: "Нет, в uDeck"
        case .sectionLinks: "Ссылки и браузер"
        case .linksWhere: "Где открывать"
        case .linksAllowed: "Разрешено в моём браузере"
        case .linksAllowedNone: "Пока ничего — сайт добавит «Всегда для…»"
        case .linksRemove: "Убрать"
        case .viewerInEditor(let name): name.map { "В \($0)" } ?? "В редакторе"
        case .viewerOf(let index, let count): "\(index) из \(count)"
        case .askMineBody(let address, let browser):
            "\(address) откроется в \(browser) — там твои аккаунты и расширения. Без твоего разрешения uDeck твой браузер не трогает"
        case .askMineAlways(let site): "Всегда для \(site)"
        case .linksOpeningChoice(let opening):
            switch opening {
            case .udeck: "Браузер uDeck"
            case .askForMine: "Мой браузер — спрашивать"
            }
        case .linksOpeningNote(let opening):
            switch opening {
            case .udeck: "Всегда, по умолчанию: ссылки, картинки, файлы — в окне uDeck, панель не прячется"
            case .askForMine: "Каждая ссылка сначала спрашивает: в твоём браузере или в uDeck"
            }
        case .sideDragToWiden: "Потяни, чтобы раскрыть списком; двойной щелчок — раскрыть или свернуть"
        case .sideUnfold(let count): "Ещё \(count) — показать"
        case .sideBoardOpen: "Все на доске"
        case .sideBoardClose: "Закрыть доску"
        case .sideBoardMore(let count): "Ещё \(count)"
        case .feedEarlierMore: "Выше есть ещё"
        case .feedEarlier(let count):
            switch count % 10 {
            case 1 where count % 100 != 11: "Выше ещё \(count) запись"
            case 2...4 where !(12...14).contains(count % 100): "Выше ещё \(count) записи"
            default: "Выше ещё \(count) записей"
            }
        case .feedActionFailed: "ошибка"
        case .feedCopy: "Копировать"
        case .feedCopied: "Скопировано"
        case .inputSend: "Отправить"
        case .inputStop: "Остановить"
        case .inputAttach: "Прикрепить файлы"
        case .inputRemoveFile: "Убрать"
        case .suggestAll: "Все"
        case .suggestRecent: "Недавние"
        case .suggestSearch: "Поиск…"
        case .suggestSearching: "Ищет…"
        case .suggestNothing: "Ничего не нашлось"
        case .suggestKeys: "↑↓ выбрать · Tab вставить · Esc закрыть"
        case .suggestOpen: "Команды, скилы и файлы (⌘/)"
        case .inputDropFiles: "Отпусти — файл прикрепится к сообщению"
        case .cardUnsupportedRow(let kind):
            "плагин прислал строку «\(kind)», которую эта версия uDeck не рисует"
        case .emptyNoPlugins: "Плагины не установлены"
        case .emptyTabEmpty: "Вкладка пуста"
        case .emptyNoPluginsBody(let path):
            "uDeck сам по себе ничего не показывает — всё в панели приходит из плагинов. Положите первый в \(path), чтобы начать."
        case .emptyTabEmptyBody: "Добавьте на эту вкладку один из установленных плагинов."
        case .emptyOpenPluginsFolder: "Открыть папку плагинов"
        case .emptyLookAgain: "Искать плагины заново"
        case .emptyAdd: "Добавить"
        case .islandNothingPlaced: "uDeck, пока ничего не размещено"
        case .islandWorstState(let state): "uDeck, худшее состояние \(state)"

        // Вкладки и кнопки самой панели
        case .tabName: "Название вкладки"
        case .tabAdd: "Добавить вкладку"
        case .tabRename: "Переименовать"
        case .tabClose: "Закрыть вкладку"
        case .tabClickAgainToRename: "Нажмите ещё раз, чтобы переименовать"
        case .tabShowThis: "Показать эту вкладку"
        case .controlRefresh: "Обновить всё сейчас"
        case .controlSettings: "Настройки"
        case .controlAddPlugin: "+ Плагин"
        case .controlAddPluginHelp: "Добавить плагин на эту вкладку"
        case .controlAddPluginHere: "Добавить плагин"
        case .controlSendAway: "Убрать панель"

        // Действия
        case .actionSave: "Сохранить"
        case .actionBack: "Назад"
        case .actionDelete: "Удалить"
        case .actionAllow: "Разрешить"
        case .actionDecline: "Отказать"
        case .actionRun: "Запустить"
        case .actionCancel: "Отмена"
        case .actionClear: "Очистить"

        // Единицы
        case .unitMilliseconds(let value): "\(value) мс"
        case .unitPoints(let value): "\(value) пт"
        case .unitSeconds(let value): String(format: "%.1f с", value)
        case .unitPercent(let value): "\(value) %"
        }
    }
}

extension Russian {
    /// Ветка или запрос на слияние, как их называет предложение: *запрос на
    /// слияние #3*, *ветка fix/uptime*.
    static func line(_ ref: PluginRef, capitalised: Bool = false, fork: String? = nil) -> String {
        let said: String
        if let number = ref.pullRequestNumber {
            said = "запрос на слияние #\(number)"
        } else if ref.kind == PluginRef.branchKind {
            said = "ветка \(ref.name ?? "")" + of(fork)
        } else if ref.isDefault {
            said = "основная ветка"
        } else {
            said = [ref.kind, ref.name].compactMap { $0 }.joined(separator: " ")
        }
        guard capitalised, let first = said.first else { return said }
        return first.uppercased() + said.dropFirst()
    }

    /// То же после «в»: *в запросе на слияние #3*, *в ветке fix/uptime*.
    static func lineIn(_ ref: PluginRef, fork: String? = nil) -> String {
        if let number = ref.pullRequestNumber { return "запросе на слияние #\(number)" }
        if ref.kind == PluginRef.branchKind { return "ветке \(ref.name ?? "")" + of(fork) }
        if ref.isDefault { return "основной ветке" }
        return [ref.kind, ref.name].compactMap { $0 }.joined(separator: " ")
    }

    /// То же после «из»: *из запроса на слияние #3*, *из ветки fix/uptime*.
    static func lineFrom(_ ref: PluginRef, fork: String? = nil) -> String {
        if let number = ref.pullRequestNumber { return "запроса на слияние #\(number)" }
        if ref.kind == PluginRef.branchKind { return "ветки \(ref.name ?? "")" + of(fork) }
        if ref.isDefault { return "основной ветки" }
        return [ref.kind, ref.name].compactMap { $0 }.joined(separator: " ")
    }

    /// Что остаётся, когда встаёт копия из другой линии истории, — по той
    /// копии, что встаёт: проверенная запускается по прежнему решению, как
    /// позволяет её версия; непроверенный код привязан к своему дереву
    /// (`ConsentBasis`) и спросит перед запуском, если именно этот код уже
    /// не разрешали.
    static func staysAfterSwitching(to copy: CopyName) -> String {
        if case .verified = copy { return "Окна плагина, его настройки и ваше решение о разрешениях останутся." }
        // Копия доверенного источника: чьё поручительство и решение по версии этого источника (S4-09).
        if case .sourceDefault(_, _, _?) = copy {
            return "Окна плагина и его настройки останутся. Код, который встанет, — из источника, которому вы доверяете: плагин спросит разрешения перед запуском, если только он ничего не просит или вы уже разрешали эту версию из этого источника."
        }
        return "Окна плагина и его настройки останутся. Код, который встанет, никто не проверял: плагин спросит разрешения перед запуском, если только вы уже не разрешали именно этот код."
    }

    /// Что идёт после имени ветки форка: *репозитория someone/udeck-plugins*
    /// — родительный падеж, в любом падеже самой ветки; у веток официального
    /// репозитория ничего.
    static func of(_ fork: String?) -> String {
        fork.map { " репозитория \($0)" } ?? ""
    }

    /// Копия, как её называет предупреждение (`CopyName`): версия и откуда она
    /// — а копия своего источника ещё и чьё за неё поручительство.
    static func copy(_ name: CopyName) -> String {
        switch name {
        case .verified(let version, let repository): "проверенная версия \(version) из \(repository)"
        case .sourceDefault(let version, let address, let trustedName):
            "версия \(version) из \(address)" + (trustedName.map { ": доверенный источник \($0)" } ?? ": не проверена")
        case .pullRequest(let number, let commit, let version):
            "версия \(version) из запроса на слияние #\(number), коммит \(commit)"
        case .branch(let branch, let commit, let version, let fork):
            "версия \(version) из ветки \(branch)\(of(fork)), коммит \(commit)"
        case .other(let commit, let version): "версия \(version), коммит \(commit)"
        }
    }

    /// Почему вставленная ссылка не прочитана (`RepositoryLink.Refusal`).
    static func linkRefusal(_ refusal: RepositoryLink.Refusal, official: String) -> String {
        switch refusal {
        case .empty: "Вставьте ссылку на запрос на слияние или на ветку \(official) либо на ветку его форка."
        case .notALink:
            "Это не ссылка на github.com. Вставьте ссылку на запрос на слияние или на ветку \(official) — такую, как её показывает браузер."
        case .notGitHub(let host):
            "\(host) — не GitHub. Проект GitLab можно добавить как отдельный источник."
        case .commit(let sha):
            "Это ссылка на один коммит" + (sha.isEmpty ? "" : ", \(sha.prefix(7))")
                + ". Установить отдельный коммит пока нельзя: вставьте ссылку на его запрос на слияние или ветку."
        case .otherRepositoryPullRequest(let repository, let number):
            "Запрос на слияние #\(number) в \(repository) — не из \(official). Вставьте вместо него ссылку на его ветку: из ветки форка \(official) установить можно."
        case .notABranch(let name): "\(name) — не то имя, которое git разрешает для ветки."
        case .unsupported:
            "Эта страница не называет ни запроса на слияние, ни ветки. Вставьте ссылку на запрос на слияние (…/pull/3) или на ветку (…/tree/имя)."
        }
    }

    /// Почему адрес, вставленный в «Добавить источник…», не прочитан (`SourceLink.Refusal`).
    static func sourceLinkRefusal(_ refusal: SourceLink.Refusal, official: String) -> String {
        switch refusal {
        case .empty:
            "Вставьте адрес репозитория GitHub или проекта GitLab — такой, как его показывает браузер: github.com/владелец/репозиторий или gitlab.com/группа/проект."
        case .notALink:
            "Это не адрес репозитория или проекта. Вставьте его таким, как его показывает браузер: github.com/владелец/репозиторий или gitlab.com/группа/проект."
        case .notHTTPS: "Источники читаются только по HTTPS: вставьте адрес, который начинается с https://."
        case .ssh: "Это адрес git по SSH. Вставьте вместо него страницу репозитория или проекта — такую, как её показывает браузер."
        case .login: "В адресе есть имя или пароль. Вставьте его без них — таким, как его показывает браузер."
        case .notARepository(let page):
            "\(page.contains(".") ? page : "github.com/\(page)") — не страница репозитория: вставьте страницу самого репозитория, github.com/владелец/репозиторий."
        case .officialCatalogue: "Это \(official), официальный каталог: его плагины уже перечислены выше, проверенные."
        case .notAProject:
            "Это не адрес проекта: вставьте страницу проекта, как gitlab.com/группа/проект, или со своим сервером и его группами."
        case .readsAsAnother(let other): "Этот адрес читается как \(other)."
        }
    }

    /// Почему ~/.udeck/sources.json нельзя использовать (`SourceList.Broken`).
    static func sourcesBroken(_ broken: SourceList.Broken) -> String {
        let until = "поэтому uDeck не читает, не добавляет и не удаляет ваши источники, пока файл не исправлен."
        return switch broken {
        case .unreadable(let detail):
            "~/.udeck/sources.json не читается, поэтому uDeck не читает, не добавляет и не удаляет ваши источники, пока это не исправлено: \(detail)"
        case .idNotDerived(let id, let named):
            "В ~/.udeck/sources.json у \(named) идентификатор \(id ?? "null"), а uDeck даёт этому репозиторию другой, \(until)"
        case .sameID(let id): "В ~/.udeck/sources.json у двух источников один идентификатор \(id), \(until)"
        case .sameRepository(let one, let other):
            "В ~/.udeck/sources.json один репозиторий указан дважды — как \(one) и как \(other), \(until)"
        }
    }

    /// Почему запись ~/.udeck/sources.json пропущена (`SourceList.Skipped`).
    static func sourceSkipped(_ skipped: SourceList.Skipped) -> String {
        let name = skipped.named ?? "запись \(skipped.position)"
        let why = switch skipped.reason {
        case .notAnEntry: "это не источник"
        case .unknownProvider(let provider):
            provider.map { "его провайдер, \($0), этот uDeck не читает" } ?? "в нём не указан провайдер"
        case .noRemoteID: "в нём нет remoteID — номера, под которым его знает сервер"
        case .address(.readsAsAnother(let other)): "он читается как \(other), а не так, как записан"
        case .address: "по такому адресу uDeck источник не читает"
        }
        return "uDeck пропускает \(name) в ~/.udeck/sources.json: \(why)."
    }

    /// Секунды с `places` знаками после запятой — как их пишут по-русски.
    static func seconds(_ value: Double, places: Int) -> String {
        Seconds.fixed(value, places: places).replacingOccurrences(of: ".", with: ",")
    }

    /// Почему запуск не удался — по-русски, с тем, что пришло вместе с
    /// причиной: кодом, сигналом, секундами. Что написала сама система или
    /// плагин (почему не запустилась программа, чем вывод не карточка),
    /// повторяется как есть.
    static func failure(_ reason: PluginFailure.Reason, say: Russian) -> String {
        switch reason {
        case .timedOut(let after):
            let shown = after == after.rounded() ? String(Int(after)) : seconds(after, places: 1)
            return "программа плагина не ответила за \(shown) с и была остановлена"
        case .exited(let code): return "программа плагина завершилась с кодом \(code)"
        case .signalled(let signal): return "программу плагина убил сигнал \(signal)"
        case .launchFailed(let detail): return "программа плагина не запустилась: \(detail)"
        case .outputLimitExceeded(let bytes):
            return "программа плагина напечатала больше предела в \(bytes) Б и была остановлена"
        case .emptyOutput: return "программа плагина ничего не напечатала"
        case .unparsableOutput(let detail): return "то, что напечатала программа плагина, — не карточка: \(detail)"
        case .notPermitted(let decision):
            switch decision {
            case .allowed: return "разрешён"
            case .disabled: return "выключен"
            case .awaitingDecision(let pending) where pending.isEmpty:
                return "ждёт вашего решения, можно ли его запускать"
            case .awaitingDecision(let pending):
                return "ждёт вашего решения: \(pending.map { say($0.summaryPhrase) }.joined(separator: ", "))"
            case .refused(let denied):
                return "нужно то, в чём вы отказали: \(denied.map { say($0.summaryPhrase) }.joined(separator: ", "))"
            }
        case .notLoadable(let problems):
            // Что не так с манифестом или папкой, говорится словами проверки
            // формата — теми же, что печатает udeck-plugin check и что стоит в
            // строке плагина в Настройках, — а они по-английски. Сказано
            // прямо, а не оставлено английским хвостом без объяснения.
            return "плагин не загружается (подробности по-английски, словами проверки плагина): "
                + problems.map(\.description).joined(separator: "; ")
        }
    }

    /// Почему был запуск — как это говорится во фразе о нём.
    static func why(_ reason: RefreshReason) -> String {
        switch reason {
        case .launch: "при запуске uDeck"
        case .interval: "по интервалу"
        case .manual: "по запросу"
        }
    }

    /// Почему «Связать папку…» ничего не связала.
    static func linkRefusal(_ refusal: FolderLinkRefusal) -> String {
        switch refusal {
        case .busy: "Сейчас устанавливается, обновляется, удаляется или связывается другой плагин; попробуйте через минуту."
        case .recordsBroken(let reason):
            "installed.json не читается, поэтому uDeck не заменяет ни один плагин, пока это не исправлено: \(reason)"
        case .failed(let reason): "Связать папку не удалось: \(reason)"
        case .folder(let reason):
            switch reason {
            case .notThere(let folder): "Папки \(folder) нет."
            case .notAFolder(let folder): "\(folder) — не папка: выберите папку плагина, ту, где лежит manifest.json."
            case .insideUDeck(let folder, let udeck):
                "\(folder) лежит внутри папки самого uDeck, \(udeck), где uDeck пишет и удаляет. Свяжите свою папку."
            case .holdsUDeck(let folder, let udeck): "В \(folder) лежит папка самого uDeck, \(udeck). Выберите саму папку плагина."
            case .noManifest(let folder): "В \(folder) нет manifest.json — это не папка плагина."
            case .manifestUnreadable(let manifest, let detail):
                "\(manifest) uDeck прочитать не может: \(detail). Ссылка называется по id из него."
            case .recordsUnreadable(let file, let detail):
                "\(file) не читается, поэтому неясно, установлен ли плагин; ничего не связано"
                    + (detail.map { " (\($0))" } ?? "") + "."
            case .taken(let link): "\(link) уже занято."
            case .cannotLink(let link, let detail): "\(link) создать не удалось: \(detail)"
            }
        }
    }

    /// Каждый отказ называет плагин, что не так и что это исправит.
    static func refusal(_ refusal: RepositoryRefusal) -> String {
        func size(_ bytes: Int) -> String { ByteCount.text(bytes, kilo: "КБ", mega: "МБ", unit: "Б", separator: ",") }
        return switch refusal {
        case .folderNameNotAnID(let folder):
            "plugins/\(folder) — не идентификатор плагина: строчные латинские буквы, цифры, «.», «_» и «-», не длиннее 64, в начале буква или цифра."
        case .noManifest(let path): "Нет \(path); без него папка — не плагин."
        case .manifestUnreadable(let path, let detail): "\(path) — не годный манифест: \(detail)"
        case .manifestIDMismatch(let declared, let folder):
            "Манифест в plugins/\(folder) называет свой id «\(declared)»; он должен совпадать с именем папки."
        case .manifestProblem(let id, let detail): "\(id): \(detail)"
        case .apiNotSpoken(let name, let version, let api):
            "\(name) \(version) написан для контракта плагинов api \(api); этот uDeck знает api \(PluginAPI.current). Обновите uDeck, чтобы его установить."
        case .needsNewerUDeck(let name, let version, let required, let running):
            "\(name) \(version) нужен uDeck \(required) или новее; это uDeck \(running). Обновите uDeck (Настройки → Общие), чтобы его установить."
        case .versionNotComparable(let name, let version):
            "Версия \(name) «\(version)» — не MAJOR.MINOR.PATCH, uDeck не может отличить её от другой; из репозитория её не установить."
        case .minUDeckNotComparable(let name, let text):
            "minUDeck у \(name) «\(text)» — не MAJOR.MINOR.PATCH, и неясно, какой выпуск uDeck нужен; из репозитория его не установить."
        case .producerMissing(let path): "Манифест запускает \(path), а в репозитории его нет."
        case .producerNotExecutable(let path):
            "\(path) закоммичен без права на запуск (режим git 100755), а uDeck берёт это право из репозитория; закоммитьте его после chmod +x."
        case .producerOutsideFolder(let path): "\(path) ведёт за пределы папки плагина."
        case .linkOrSubmodule(let path, let isLink):
            "\(path) — \(isLink ? "символическая ссылка" : "подмодуль"); в плагине из репозитория могут быть только файлы и папки."
        case .nameNotAllowed(let path):
            "\(path): в именах можно только латинские буквы, цифры, «.», «_» и «-», и имя не может начинаться с «.»"
        case .namesDifferOnlyInCase(let path, let other):
            "\(path) и \(other) различаются только регистром букв, а диск Mac считает их одним файлом."
        case .tooLarge(let id, let bytes, let files):
            "\(id) — это \(size(bytes)) в \(files) файлах; uDeck ставит плагины до 10 МБ и до \(RepositoryRules.maximumFiles) файлов."
        case .fileTooLarge(let path, let bytes):
            "\(path) весит \(size(bytes)); один файл плагина может быть не больше 5 МБ."
        case .nestedTooDeep(let path): "\(path) вложен глубже \(RepositoryRules.maximumDepth) папок."
        case .sizeNotListed(let path): "Репозиторий не указал размер \(path)."
        case .arrivedDifferent(let path, let expected, let got):
            "\(path) пришёл не таким, как его перечисляет репозиторий (ожидался \(expected), пришёл \(got)); ничего не установлено."
        case .folderDoesNotAddUp(let id):
            "Файлы \(id) не складываются в ту папку, которую перечисляет репозиторий; ничего не установлено."
        case .lfsPointer(let path):
            "\(path) — указатель Git LFS, а не сам файл; содержимое LFS uDeck не скачивает."
        case .arrivedLarger(let path, _):
            "\(path) пришёл больше, чем указано в репозитории; ничего не установлено."
        case .failsTheUsualChecks(_, let detail): detail
        case .notTheVersionShown(let id, let shown, let arrived):
            "\(id) пришёл версией \(arrived), а не \(shown), как показывал каталог; ничего не установлено. Проверьте снова."
        case .folderAppeared(let id):
            "Пока uDeck устанавливал, в папке плагинов появилась папка \(id); ничего не изменено."
        }
    }
}
