# Writes Translate/<EN|RU|UA>/*.json from one table, so the three languages
# always hold the same keys.
#   python art/make_translations.py
import json
import os

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.join(HERE, "..", "Contents", "mods", "DeliriumHeating", "42", "media", "lua", "shared", "Translate")

# key: (EN, RU, UA). A literal percent sign is written %% (the strings go
# through Java's Formatter).
IG = {
    "Kind_pipe": ("Heating pipe", "Труба отопления", "Труба опалення"),
    "Kind_pump": ("Pump station", "Насосная станция", "Насосна станція"),
    "Kind_inlet": ("Heat unit", "Тепловой узел", "Тепловий вузол"),
    "Kind_radiator": ("Radiator", "Радиатор", "Радіатор"),
    "Kind_boiler": ("Boiler house", "Котельная", "Котельня"),
    "Kind_intake": ("Water intake", "Водозабор", "Водозабір"),
    "Kind_mill": ("Pipe mill", "Трубный станок", "Трубний верстат"),
    "PowerViewShow": ("Show squares with power", "Показать клетки с током", "Показати клітинки зі струмом"),
    "PowerViewHide": ("Hide squares with power", "Скрыть клетки с током", "Сховати клітинки зі струмом"),
    "PowerViewOn": ("Green: power from a generator or a panel; blue: the mains (25 cells around, this floor)",
                    "Зелёные — ток от генератора или щитка, синие — от городской сети (25 клеток вокруг, этот этаж)",
                    "Зелені — струм від генератора чи щитка, сині — від міської мережі (25 клітинок навколо, цей поверх)"),
    "PowerViewOff": ("Power view off", "Подсветка тока выключена", "Підсвітку струму вимкнено"),
    "Kind_panel": ("House power panel", "Домовой щиток", "Будинковий щиток"),
    "PanelOutside": ("A power panel goes on the outside of a wall: stand outdoors",
                     "Щиток ставится снаружи стены: встаньте на улице",
                     "Щиток ставиться ззовні стіни: станьте надворі"),
    "PanelOn": ("Powered: the house has electricity", "Под напряжением: в доме есть электричество",
                "Під напругою: у будинку є електрика"),
    "PanelOff": ("No power", "Нет напряжения", "Немає напруги"),
    "PanelRange": ("Powers everything within %1 cells, %2 floors up and down",
                   "Питает всё в радиусе %1 клеток, на %2 этажа вверх и вниз",
                   "Живить усе в радіусі %1 клітинок, на %2 поверхи вгору й униз"),
    "PanelPrototype": ("Test version: always on, no lines or power station yet.",
                       "Тестовая версия: всегда включён, линий и электростанции пока нет.",
                       "Тестова версія: завжди увімкнений, ліній і електростанції поки немає."),
    "MillNoPower": ("No electricity: the mill stands", "Нет электричества: станок стоит",
                    "Немає електрики: верстат стоїть"),
    "MillNoSheets": ("No sheet metal on you", "У вас нет листов металла", "У вас немає листів металу"),
    "MillMade": ("Pipes made: %1 out of %2 sheets", "Сделано труб: %1, ушло листов: %2", "Зроблено труб: %1, пішло листів: %2"),
    "MillRate": ("One sheet of metal makes %1 pipes of either kind (welding by hand: 2).",
                 "Из листа металла выходит %1 трубы любого вида (сваркой вручную — 2).",
                 "З листа металу виходить %1 труби будь-якого виду (зварюванням вручну — 2)."),
    "MillSheets": ("Sheet metal on you: %1 (a run takes up to %2)", "Листов металла при себе: %1 (за раз — до %2)",
                   "Листів металу при собі: %1 (за раз — до %2)"),
    "MillMake_pipe": ("Make heating pipes: %1 (%2 sheets)", "Сделать трубы отопления: %1 (листов: %2)",
                      "Зробити труби опалення: %1 (листів: %2)"),
    "MillMake_coldpipe": ("Make cold water pipes: %1 (%2 sheets)", "Сделать трубы холодной воды: %1 (листов: %2)",
                          "Зробити труби холодної води: %1 (листів: %2)"),
    "Kind_support": ("Pipe support", "Опора трубы", "Опора труби"),
    "Kind_tap": ("Water unit", "Узел водоснабжения", "Вузол водопостачання"),
    "Kind_coldpipe": ("Cold water pipe", "Труба холодной воды", "Труба холодної води"),
    "TapFed": ("Water from an intake reaches it", "Вода от водозабора подведена", "Воду від водозабору підведено"),
    "TapDry": ("No water from an intake reaches it", "Вода от водозабора не доходит", "Вода від водозабору не доходить"),
    "TapTank": ("Tank: %1 of %2 l", "Бак: %1 из %2 л", "Бак: %1 з %2 л"),
    "TapClean": ("Gives clean water", "Даёт чистую воду", "Дає чисту воду"),
    "TapTainted": ("Gives river water as it is: boil it before drinking",
                   "Даёт речную воду как есть: перед питьём кипятить",
                   "Дає річкову воду як є: перед питтям кип'ятити"),
    "TapRadius": ("Tops up the sinks, toilets and baths within %1 cells, three floors up and down, every 10 minutes",
                  "Раз в 10 минут доливает раковины, унитазы и ванны в радиусе %1 клеток, на три этажа вверх и вниз",
                  "Раз на 10 хвилин доливає раковини, унітази й ванни в радіусі %1 клітинок, на три поверхи вгору й вниз"),
    "TapFixtures": ("Plumbing in its radius: %1, taking water: %2",
                    "Сантехники в радиусе: %1, принимает воду: %2",
                    "Сантехніки в радіусі: %1, приймає воду: %2"),
    "TapRate": ("The intake fills the tank by up to %1 l a game hour",
                "Водозабор наполняет бак до %1 л за игровой час",
                "Водозабір наповнює бак до %1 л за ігрову годину"),
    "SupportInfo": ("A steel post under a pipe laid a level up. Only for the look: the pipe hangs without it too.",
                    "Стальная опора под трубу, проложенную этажом выше. Только для вида: труба висит и без неё.",
                    "Сталева опора під трубу, прокладену поверхом вище. Лише для вигляду: труба висить і без неї."),
    "NoData": ("No data from the server yet", "Данные с сервера ещё не пришли", "Дані з сервера ще не надійшли"),
    # boiler
    "Burning": ("The furnace is burning", "Топка горит", "Топка горить"),
    "OutOfFuel": ("Lit, but out of fuel", "Растоплена, но топливо кончилось", "Розпалена, але паливо скінчилося"),
    "OutOfWater": ("Lit, but there is no water in the boiler", "Растоплена, но в котле нет воды",
                   "Розпалена, але в котлі немає води"),
    "Off": ("The furnace is out", "Топка погашена", "Топка погашена"),
    "Temp": ("Water temperature: %1 C", "Температура воды: %1 °C", "Температура води: %1 °C"),
    "Fuel": ("Fuel: %1 of %2", "Топливо: %1 из %2", "Паливо: %1 з %2"),
    "Water": ("Water in the boiler: %1 of %2 l", "Вода в котле: %1 из %2 л", "Вода в котлі: %1 з %2 л"),
    "SupplyYes": ("Water intake connected", "Водозабор подключён", "Водозабір підключено"),
    "SupplyNo": ("No working water intake connected", "Работающий водозабор не подключён",
                 "Працюючий водозабір не підключено"),
    "Radiators": ("Radiators fed: %1", "Радиаторов на линии: %1", "Радіаторів на лінії: %1"),
    "BurnRate": ("Burns %1 an hour, enough for %2 h", "Расход %1 в час, хватит на %2 ч",
                 "Витрата %1 на годину, вистачить на %2 год"),
    "SwitchOn": ("Light the furnace", "Растопить", "Розпалити"),
    "SwitchOff": ("Put the furnace out", "Погасить", "Погасити"),
    "SwitchedOn": ("The furnace is lit", "Котельная растоплена", "Котельню розпалено"),
    "SwitchedOff": ("The furnace is out", "Котельная погашена", "Котельню погашено"),
    "NoFuelItems": ("Nothing to burn on you: logs, planks, charcoal, coke, a propane tank or petrol",
                    "С собой нет топлива: брёвна, доски, уголь, кокс, баллон пропана или бензин",
                    "Із собою немає палива: колоди, дошки, вугілля, кокс, балон пропану або бензин"),
    "LoadGroup": ("%1 x%2 (+%3)", "%1 x%2 (+%3)", "%1 x%2 (+%3)"),
    "Loaded": ("Fuel loaded: +%1, now %2", "Топливо загружено: +%1, теперь %2", "Паливо завантажено: +%1, тепер %2"),
    "Full": ("The furnace is full", "Топка полна", "Топка повна"),
    "NoRoom": ("Not enough room in the furnace for that", "Это в топку уже не влезет", "Це в топку вже не влізе"),
    "TooFar": ("Come up to the boiler house", "Подойдите к котельной", "Підійдіть до котельні"),
    "FillFuel": ("Admin: fill with fuel", "Админ: заполнить топливом", "Адмін: заповнити паливом"),
    "FillWater": ("Admin: fill with water", "Админ: заполнить водой", "Адмін: заповнити водою"),
    "Refuelled": ("Fuel: %1", "Топливо: %1", "Паливо: %1"),
    "WaterFilled": ("Water: %1 l", "Вода: %1 л", "Вода: %1 л"),
    # other devices
    "RadiatorDry": ("No heat unit with hot water in range", "Рядом нет теплового узла с горячей водой",
                    "Поруч немає теплового вузла з гарячою водою"),
    "RadiatorCold": ("Connected, the water is cold", "Подключён, вода холодная", "Підключений, вода холодна"),
    "RadiatorHot": ("Heating: %1%%", "Греет: %1%%", "Гріє: %1%%"),
    "Works": ("Working", "Работает", "Працює"),
    "PumpNoPower": ("No electricity: the water goes no further", "Нет электричества: дальше воду не качает",
                    "Немає електрики: далі воду не качає"),
    "IntakeNoPower": ("No electricity: no water is pumped", "Нет электричества: вода не качается",
                      "Немає електрики: вода не качається"),
    "InletFed": ("Hot water reaches it", "Горячая вода подведена", "Гарячу воду підведено"),
    "InletDry": ("Hot water does not reach it", "Горячая вода не доходит", "Гаряча вода не доходить"),
    "InletRadius": ("Serves the radiators within %1 cells", "Питает радиаторы в радиусе %1 клеток",
                    "Живить радіатори в радіусі %1 клітинок"),
    "RadiatorWarm": ("Heating the room", "Греет комнату", "Гріє кімнату"),
    "RadiatorAir": ("Air at the radiator: up to %1 C", "Воздух у радиатора: до %1 °C", "Повітря біля радіатора: до %1 °C"),
    "RadiatorReach": ("The heat spreads %1 cells; walls and closed doors stop it",
                      "Тепло расходится на %1 клеток; стены и закрытые двери его не пропускают",
                      "Тепло розходиться на %1 клітинок; стіни й зачинені двері його не пропускають"),
    "InletRads": ("Radiators in its radius: %1", "Радиаторов в радиусе: %1", "Радіаторів у радіусі: %1"),
    "PumpPush": ("With power it sends the water %1 cells further", "С питанием гонит воду дальше на %1 клеток",
                 "З живленням жене воду далі на %1 клітинок"),
    "IntakeBoilers": ("Boiler houses its water reaches: %1", "Котельных, до которых доходит вода: %1",
                      "Котелень, до яких доходить вода: %1"),
    "IntakeOutput": ("Output: %1 l a game hour to each of them", "Подача: %1 л за игровой час каждой из них",
                     "Подача: %1 л за ігрову годину кожній із них"),
    "IntakeReachLine": ("Without a pump the water goes %1 cells of pipe", "Без насоса вода проходит %1 клеток трубы",
                        "Без насоса вода проходить %1 клітинок труби"),
    "BoilerReachLine": ("Without a pump the hot water goes %1 cells of pipe",
                        "Без насоса горячая вода проходит %1 клеток трубы",
                        "Без насоса гаряча вода проходить %1 клітинок труби"),
    "WaterRate": ("Water lost: %1 l an hour while burning", "Потери воды: %1 л в час, пока горит",
                  "Втрати води: %1 л на годину, поки горить"),
    "WarmHint": ("Radiators start to warm at %1 C and give full heat at %2 C",
                 "Радиаторы начинают греть при %1 °C, на полную — с %2 °C",
                 "Радіатори починають гріти при %1 °C, на повну — з %2 °C"),
    "BuiltBy": ("Built by: %1", "Построил: %1", "Збудував: %1"),
    "FuelOnYou": ("Fuel on you:", "Топливо с собой:", "Паливо із собою:"),
    "LoadBtn": ("Load", "Загрузить", "Завантажити"),
    "LoadAllBtn": ("Load everything", "Загрузить всё", "Завантажити все"),
    "MoreFuel": ("and %1 more kinds of fuel", "и ещё видов топлива: %1", "і ще видів палива: %1"),
    "NoRecord": ("The server holds nothing here (removed, or the save rolled back)",
                 "На сервере здесь ничего нет (убрано или откатилось сохранение)",
                 "На сервері тут нічого немає (прибрано або відкотилося збереження)"),
    # building
    "Build": ("Heating", "Отопление", "Опалення"),
    "PlaceItem": ("Place", "Поставить", "Поставити"),
    "RemovePipes": ("Remove pipes", "Убрать трубы", "Прибрати труби"),
    "CursorHint": ("Click - place, R or drag - turn, right click - cancel",
                   "ЛКМ — поставить, R или протянуть — повернуть, ПКМ — отмена",
                   "ЛКМ — поставити, R або протягнути — повернути, ПКМ — скасувати"),
    "CursorHintPlain": ("Click - place, right click - cancel", "ЛКМ — поставить, ПКМ — отмена",
                        "ЛКМ — поставити, ПКМ — скасувати"),
    "CursorHintPipe": ("Click - one pipe, hold and drag - a run, R - a level up, right click - cancel",
                       "ЛКМ — одна труба, зажать и протянуть — трасса, R — этажом выше, ПКМ — отмена",
                       "ЛКМ — одна труба, затиснути й протягнути — траса, R — поверхом вище, ПКМ — скасувати"),
    "CursorHintUnpipe": ("Hold and drag over the pipes to take them off, R - a level up, right click - cancel",
                         "Зажать и протянуть по трубам — убрать их, R — этажом выше, ПКМ — отмена",
                         "Затиснути й протягнути по трубах — прибрати їх, R — поверхом вище, ПКМ — скасувати"),
    "CursorLevelUp": ("Pipes a level up, over the cells you point at",
                      "Трубы этажом выше, над клетками под курсором",
                      "Труби поверхом вище, над клітинками під курсором"),
    "CursorLevelOwn": ("Pipes on your level", "Трубы на своём этаже", "Труби на своєму поверсі"),
    "Remove": ("Admin: remove", "Админ: убрать", "Адмін: прибрати"),
    "Dismantle": ("Take apart", "Разобрать", "Розібрати"),
    "Placed": ("Placed", "Поставлено", "Поставлено"),
    "Removed": ("Removed", "Убрано", "Прибрано"),
    "NoRights": ("Only an admin builds the heating here", "Строить отопление здесь может только админ",
                 "Будувати опалення тут може лише адмін"),
    # Delirium Economy: the activity the admin ticks for an organization.
    "Activity": ("Heat supply", "Теплоснабжение", "Теплопостачання"),
    "NotService": ("Only the staff of a heat supply organization build and take apart the heating network",
                   "Сеть отопления строят и разбирают только сотрудники организации теплоснабжения",
                   "Мережу опалення будують і розбирають лише працівники організації теплопостачання"),
    "NeedTool": ("A pipe wrench is needed", "Нужен разводной ключ", "Потрібен розвідний ключ"),
    "NeedItem": ("The part for it is not on you", "Нужной детали с собой нет", "Потрібної деталі з собою немає"),
    "NeedWater": ("A water intake goes next to a river or a lake", "Водозабор ставится у реки или озера",
                  "Водозабір ставиться біля річки чи озера"),
    "ComeCloser": ("Come closer", "Подойдите ближе", "Підійдіть ближче"),
    "Safehouse": ("This is somebody else's safehouse", "Это чужое убежище", "Це чуже сховище"),
    "NotLoaded": ("The place is not loaded, come closer", "Место не загружено, подойдите ближе",
                  "Місце не завантажене, підійдіть ближче"),
    "Occupied": ("The place is taken", "Место занято", "Місце зайняте"),
    "NoFloor": ("No floor there", "Там нет пола", "Там немає підлоги"),
    "LineTooLong": ("One run is %1 cells at most", "Одна трасса — не длиннее %1 клеток",
                    "Одна траса — не довша за %1 клітинок"),
    "LineLaid": ("Pipes laid: %1", "Проложено труб: %1", "Прокладено труб: %1"),
    "LineStopped": ("Pipes laid: %1, then stopped: %2", "Проложено труб: %1, дальше стоп: %2",
                    "Прокладено труб: %1, далі стоп: %2"),
    "LineRemoved": ("Pipes removed: %1", "Убрано труб: %1", "Прибрано труб: %1"),
    "ProbeHeatYes": ("Hot water: gets here, %1 cells to spare", "Горячая вода: доходит, запас %1 клеток",
                     "Гаряча вода: доходить, запас %1 клітинок"),
    "ProbeHeatNo": ("Hot water: does not get here", "Горячая вода: не доходит", "Гаряча вода: не доходить"),
    "ProbeWaterYes": ("Intake water: gets here, %1 cells to spare", "Вода водозабора: доходит, запас %1 клеток",
                      "Вода водозабору: доходить, запас %1 клітинок"),
    "ProbeWaterNo": ("Intake water: does not get here", "Вода водозабора: не доходит", "Вода водозабору: не доходить"),
}

# Whole keys: the crafting tab.
IG_PLAIN = {
    "IGUI_CraftingCategories_Heating": ("Heating", "Отопление", "Опалення"),
}

ITEMS = {
    "DelHeat.Pipe": ("Heating Pipe", "Труба отопления", "Труба опалення"),
    "DelHeat.Radiator": ("Radiator", "Радиатор", "Радіатор"),
    "DelHeat.Support": ("Pipe Support", "Опора трубы", "Опора труби"),
    "DelHeat.WaterUnit": ("Water Unit", "Узел водоснабжения", "Вузол водопостачання"),
    "DelHeat.ColdPipe": ("Cold Water Pipe", "Труба холодной воды", "Труба холодної води"),
    "DelHeat.Inlet": ("Heat Unit", "Тепловой узел", "Тепловий вузол"),
    "DelHeat.Pump": ("Pump Station", "Насосная станция", "Насосна станція"),
    "DelHeat.Intake": ("Water Intake Kit", "Комплект водозабора", "Комплект водозабору"),
    "DelHeat.Boiler": ("Boiler House Kit", "Комплект котельной", "Комплект котельні"),
    "DelHeat.PipeMill": ("Pipe Mill Kit", "Комплект трубного станка", "Комплект трубного верстата"),
    "DelHeat.PowerPanel": ("House Power Panel", "Домовой щиток", "Будинковий щиток"),
    "DelHeat.PanelGen_N": ("House Power Panel", "Домовой щиток", "Будинковий щиток"),
    "DelHeat.PanelGen_W": ("House Power Panel", "Домовой щиток", "Будинковий щиток"),
    "DelHeat.PanelGen_S": ("House Power Panel", "Домовой щиток", "Будинковий щиток"),
    "DelHeat.PanelGen_E": ("House Power Panel", "Домовой щиток", "Будинковий щиток"),
    "DelHeat.Mov_PalletPipe": ("Pallet of Heating Pipes", "Поддон труб отопления", "Піддон труб опалення"),
    "DelHeat.Mov_PalletColdPipe": ("Pallet of Cold Water Pipes", "Поддон труб холодной воды",
                                   "Піддон труб холодної води"),
}

# Names of the tiles standing on the ground: CustomName with "_" for spaces.
MOVEABLES = {
    "Pallet_of_Heating_Pipes": ("Pallet of Heating Pipes", "Поддон труб отопления", "Піддон труб опалення"),
    "Pallet_of_Cold_Water_Pipes": ("Pallet of Cold Water Pipes", "Поддон труб холодной воды",
                                   "Піддон труб холодної води"),
}

RECIPES = {
    "MakeHeatingPipe": ("Make Heating Pipes", "Сделать трубы отопления", "Зробити труби опалення"),
    "MakeHeatingRadiator": ("Make a Radiator", "Сделать радиатор", "Зробити радіатор"),
    "MakePipeSupport": ("Make a Pipe Support", "Сварить опору трубы", "Зварити опору труби"),
    "MakeWaterUnit": ("Make a Water Unit", "Собрать узел водоснабжения", "Зібрати вузол водопостачання"),
    "MakeColdPipe": ("Make Cold Water Pipes", "Сделать трубы холодной воды", "Зробити труби холодної води"),
    "MakeHeatUnit": ("Make a Heat Unit", "Собрать тепловой узел", "Зібрати тепловий вузол"),
    "MakeHeatingPump": ("Make a Pump Station", "Собрать насосную станцию", "Зібрати насосну станцію"),
    "MakeWaterIntake": ("Make a Water Intake Kit", "Собрать комплект водозабора", "Зібрати комплект водозабору"),
    "MakeBoilerHouse": ("Make a Boiler House Kit", "Собрать комплект котельной", "Зібрати комплект котельні"),
    "MakePipeMill": ("Make a Pipe Mill Kit", "Собрать комплект трубного станка", "Зібрати комплект трубного верстата"),
    "CreatePalletHeatingPipes": ("Stack Heating Pipes on a Pallet", "Уложить трубы отопления на поддон",
                                 "Укласти труби опалення на піддон"),
    "OpenPalletHeatingPipes": ("Unload a Pallet of Heating Pipes", "Разгрузить поддон труб отопления",
                               "Розвантажити піддон труб опалення"),
    "CreatePalletColdPipes": ("Stack Cold Water Pipes on a Pallet", "Уложить трубы холодной воды на поддон",
                              "Укласти труби холодної води на піддон"),
    "OpenPalletColdPipes": ("Unload a Pallet of Cold Water Pipes", "Разгрузить поддон труб холодной воды",
                            "Розвантажити піддон труб холодної води"),
}

HOW = ("Right-click it: Place. A pipe wrench is needed.",
       "ПКМ по детали: «Поставить». Нужен разводной ключ.",
       "ПКМ по деталі: «Поставити». Потрібен розвідний ключ.")


# Everything but a radiator.
SERVICE = ("Built only by the staff of a heat supply organization.",
           "Ставят только сотрудники организации теплоснабжения.",
           "Ставлять лише працівники організації теплопостачання.")


def how(en, ru, ua):
    return (en + " " + HOW[0], ru + " " + HOW[1], ua + " " + HOW[2])


def net(en, ru, ua):
    return how(en + " " + SERVICE[0], ru + " " + SERVICE[1], ua + " " + SERVICE[2])


TOOLTIPS = {
    "Tooltip_DelHeat_Pipe": net(
        "Carries the hot water from a boiler house to the heat units; does not join a cold water pipe. Laid one by one, or as a run: hold the button and drag. Above the ground it needs no floor: lay it out into the air from an upper floor, or press R and lay it a level up from the ground.",
        "Несёт горячую воду от котельной к тепловым узлам; с трубой холодной воды не стыкуется. Кладётся по одной или трассой: зажмите кнопку и протяните. Выше земли пол не нужен: ведите трассу в воздух с верхнего этажа или нажмите R и кладите этажом выше прямо с земли.",
        "Несе гарячу воду від котельні до теплових вузлів; з трубою холодної води не стикується. Кладеться по одній або трасою: затисніть кнопку й протягніть. Вище землі підлога не потрібна: ведіть трасу в повітря з верхнього поверху або натисніть R і кладіть поверхом вище просто із землі."),
    "Tooltip_DelHeat_ColdPipe": net(
        "Steel with a bluish-grey tint. Carries the cold water from a water intake to the boiler houses and the water units; does not join a heating pipe. Laid like a heating pipe, on the ground or a level up.",
        "Сталь с серо-голубым отливом. Несёт холодную воду от водозабора к котельным и узлам водоснабжения; с трубой отопления не стыкуется. Кладётся как труба отопления, по земле или этажом выше.",
        "Сталь із сіро-блакитним відливом. Несе холодну воду від водозабору до котелень і вузлів водопостачання; з трубою опалення не стикується. Кладеться як труба опалення, по землі або поверхом вище."),
    "Tooltip_DelHeat_Support": net(
        "A steel lattice post one level high. Stands on the ground under a pipe laid a level up. Only for the look.",
        "Стальная решётчатая опора высотой в этаж. Ставится на землю под трубу, проложенную этажом выше. Только для вида.",
        "Сталева ґратчаста опора заввишки з поверх. Ставиться на землю під трубу, прокладену поверхом вище. Лише для вигляду."),
    "Tooltip_DelHeat_Radiator": how(
        "Warms a room when a heat unit with hot water is within range. Needs no pipe of its own.",
        "Греет комнату, если рядом есть тепловой узел с горячей водой. Своя труба не нужна.",
        "Гріє кімнату, якщо поруч є тепловий вузол з гарячою водою. Своя труба не потрібна."),
    "Tooltip_DelHeat_PowerPanel": (
        "Test version, admins only: goes on the outside of a house wall and powers the house like a generator, with no fuel and no noise.",
        "Тестовая версия, только для админов: ставится снаружи на стену дома и питает дом как генератор, без топлива и шума.",
        "Тестова версія, лише для адмінів: ставиться ззовні на стіну будинку й живить будинок як генератор, без пального й шуму."),
    "Tooltip_DelHeat_PipeMill": how(
        "2x2 cells: with electricity makes 4 pipes of either kind out of a sheet of metal, with no torch and no skill (welding by hand gives 2). Anybody may build and use it.",
        "2x2 клетки: с электричеством делает из листа металла 4 трубы любого вида, без горелки и навыка (сваркой вручную — 2). Ставить и работать на нём может любой.",
        "2x2 клітинки: з електрикою робить з листа металу 4 труби будь-якого виду, без пальника й навички (зварюванням вручну — 2). Ставити й працювати на ньому може будь-хто."),
    "Tooltip_DelHeat_Inlet": net(
        "Stands at a wall of a house on the end of a heating pipe and feeds the radiators around it.",
        "Ставится у стены дома на конце трубы отопления и питает радиаторы вокруг себя.",
        "Ставиться біля стіни будинку на кінці труби опалення й живить радіатори навколо себе."),
    "Tooltip_DelHeat_WaterUnit": net(
        "Stands at a wall of a house on a cold water pipe from a water intake. Keeps a tank of water and tops up the sinks, toilets and baths around it; nothing needs to be plumbed.",
        "Ставится у стены дома на трубе холодной воды от водозабора. Держит бак воды и доливает раковины, унитазы и ванны вокруг себя; подключать их не нужно.",
        "Ставиться біля стіни будинку на трубі холодної води від водозабору. Тримає бак води й доливає раковини, унітази й ванни навколо себе; підключати їх не потрібно."),
    "Tooltip_DelHeat_Pump": net(
        "Sends the water further along the pipe. Carries its own length of pipe and joins pipes only at its two ends: turn it along the line. Needs electricity.",
        "Гонит воду дальше по трубе. Идёт со своим отрезком трубы и стыкуется только двумя концами: поверните её вдоль линии. Нужно электричество.",
        "Жене воду далі трубою. Має власний відрізок труби й стикується лише двома кінцями: поверніть її вздовж лінії. Потрібна електрика."),
    "Tooltip_DelHeat_Intake": net(
        "2x2 cells by a river or a lake: pumps water into the cold water pipes to the boiler houses and water units. A pipe joins it only at its outlet. Needs electricity.",
        "2x2 клетки у реки или озера: качает воду по трубам холодной воды к котельным и узлам водоснабжения. Труба стыкуется только с её выходом. Нужно электричество.",
        "2x2 клітинки біля річки чи озера: качає воду трубами холодної води до котелень і вузлів водопостачання. Труба стикується лише з її виходом. Потрібна електрика."),
    "Tooltip_DelHeat_Boiler": net(
        "2x3 cells: burns fuel and heats the water for a whole neighbourhood. Pipes join it only at the two outlets by its tank: the bluish-grey one takes the cold water pipe, the other gives the hot water to the heating pipe.",
        "2x3 клетки: жжёт топливо и греет воду на целый район. Трубы стыкуются только с двумя выходами у бака: к серо-голубому — труба холодной воды, от другого — труба отопления.",
        "2x3 клітинки: палить паливо й гріє воду на цілий район. Труби стикуються лише з двома виходами біля бака: до сіро-блакитного — труба холодної води, від іншого — труба опалення."),
}

SANDBOX = {
    "": ("Delirium Heating", "Delirium Heating", "Delirium Heating"),
    "PlayersBuild": ("Players build the heating", "Игроки строят отопление", "Гравці будують опалення"),
    "PlayersBuild_tooltip": (
        "With the crafted parts and a pipe wrench; the parts come back when a thing is taken apart. Radiators: any player. Everything else: the head and staff of an organization with the Heat supply activity (Delirium Economy, ticked by an admin). Off: only admins build.",
        "Из скрафченных деталей и с разводным ключом; при разборке деталь возвращается. Радиаторы — любой игрок. Всё остальное — голова и сотрудники организации с видом деятельности «Теплоснабжение» (Delirium Economy, галочку ставит админ). Выключено — строят только админы.",
        "Зі скрафчених деталей і з розвідним ключем; при розбиранні деталь повертається. Радіатори — будь-який гравець. Усе інше — голова і працівники організації з видом діяльності «Теплопостачання» (Delirium Economy, галочку ставить адмін). Вимкнено — будують лише адміни."),
    "FuelCapacity": ("Furnace capacity, fuel units", "Вместимость топки, единиц топлива",
                     "Місткість топки, одиниць палива"),
    "FuelCapacity_tooltip": (
        "How much fuel a boiler house holds. One unit is one game hour of an idle boiler.",
        "Сколько топлива вмещает котельная. Одна единица — один игровой час работы котельной без радиаторов.",
        "Скільки палива вміщує котельня. Одна одиниця — одна ігрова година роботи котельні без радіаторів."),
    "BurnPerHour": ("Fuel burnt per game hour", "Расход топлива за игровой час", "Витрата палива за ігрову годину"),
    "BurnPerHour_tooltip": (
        "Units a lit boiler burns every game hour whatever it feeds.",
        "Сколько единиц растопленная котельная сжигает за игровой час независимо от нагрузки.",
        "Скільки одиниць розпалена котельня спалює за ігрову годину незалежно від навантаження."),
    "BurnPerRadiator": ("Extra fuel per radiator per hour", "Добавка к расходу за каждый радиатор в час",
                        "Додаток до витрати за кожен радіатор на годину"),
    "BurnPerRadiator_tooltip": (
        "Added to the hourly burn for every radiator the boiler feeds.",
        "Прибавляется к часовому расходу за каждый радиатор, который питает эта котельная.",
        "Додається до годинної витрати за кожен радіатор, який живить ця котельня."),
    "HeatUpPerMinute": ("Water heats up, degrees per game minute", "Нагрев воды, градусов за игровую минуту",
                        "Нагрів води, градусів за ігрову хвилину"),
    "HeatUpPerMinute_tooltip": (
        "Radiators start to warm at 30 degrees of water and give full heat at 80.",
        "Радиаторы начинают греть при 30 градусах воды и выходят на полную при 80.",
        "Радіатори починають гріти при 30 градусах води і виходять на повну при 80."),
    "CoolDownPerMinute": ("Water cools down, degrees per game minute", "Остывание воды, градусов за игровую минуту",
                          "Охолодження води, градусів за ігрову хвилину"),
    "CoolDownPerMinute_tooltip": (
        "While the furnace is out or has no fuel or water.",
        "Пока топка погашена либо в ней нет топлива или воды.",
        "Поки топка погашена або в ній немає палива чи води."),
    "WaterCapacity": ("Boiler water tank, litres", "Бак воды котельной, литров", "Бак води котельні, літрів"),
    "WaterCapacity_tooltip": (
        "A boiler house without water does not burn. The tank is filled by water intakes through the pipes.",
        "Котельная без воды не горит. Бак наполняют водозаборы по трубам.",
        "Котельня без води не горить. Бак наповнюють водозабори трубами."),
    "WaterPerHour": ("Water lost per game hour, litres", "Потери воды за игровой час, литров",
                     "Втрати води за ігрову годину, літрів"),
    "WaterPerHour_tooltip": (
        "What a burning boiler loses every game hour whatever it feeds.",
        "Сколько горящая котельная теряет за игровой час независимо от нагрузки.",
        "Скільки розпалена котельня втрачає за ігрову годину незалежно від навантаження."),
    "WaterPerRadiator": ("Extra water per radiator per hour, litres", "Добавка к потерям за каждый радиатор в час, литров",
                         "Додаток до втрат за кожен радіатор на годину, літрів"),
    "WaterPerRadiator_tooltip": (
        "Added to the hourly loss for every radiator the boiler feeds.",
        "Прибавляется к часовым потерям за каждый радиатор, который питает эта котельная.",
        "Додається до годинних втрат за кожен радіатор, який живить ця котельня."),
    "IntakeRate": ("Water intake output, litres per game hour", "Подача водозабора, литров за игровой час",
                   "Подача водозабору, літрів за ігрову годину"),
    "IntakeRate_tooltip": (
        "What every working intake adds to each boiler house its water reaches.",
        "Сколько каждый работающий водозабор добавляет каждой котельной, до которой доходит его вода.",
        "Скільки кожен працюючий водозабір додає кожній котельні, до якої доходить його вода."),
    "IntakeReach": ("Reach of a water intake, cells", "Дальность водозабора, клеток", "Дальність водозабору, клітинок"),
    "IntakeReach_tooltip": (
        "How many cells of pipe the water travels from an intake without a pump.",
        "Сколько клеток трубы вода проходит от водозабора без насоса.",
        "Скільки клітинок труби вода проходить від водозабору без насоса."),
    "BoilerReach": ("Reach of a boiler house, cells", "Дальность котельной, клеток", "Дальність котельні, клітинок"),
    "BoilerReach_tooltip": (
        "How many cells of pipe the hot water travels from a boiler house without a pump.",
        "Сколько клеток трубы горячая вода проходит от котельной без насоса.",
        "Скільки клітинок труби гаряча вода проходить від котельні без насоса."),
    "PumpReach": ("Reach of a pump station, cells", "Дальность насосной станции, клеток",
                  "Дальність насосної станції, клітинок"),
    "PumpReach_tooltip": (
        "A working pump sends the water that reached it this many cells further.",
        "Работающий насос отправляет дошедшую до него воду ещё на столько клеток.",
        "Працюючий насос відправляє воду, що дійшла до нього, ще на стільки клітинок."),
    "PumpNeedsPower": ("Pumps and intakes need electricity", "Насосам и водозаборам нужно электричество",
                       "Насосам і водозаборам потрібна електрика"),
    "PumpNeedsPower_tooltip": (
        "They work only on a powered square (a generator nearby). Without power a pump passes the water like a plain pipe and an intake gives none.",
        "Работают только на запитанной клетке (рядом генератор). Без питания насос пропускает воду как обычная труба, а водозабор воды не даёт.",
        "Працюють лише на заживленій клітинці (поруч генератор). Без живлення насос пропускає воду як звичайна труба, а водозабір води не дає."),
    "InletRadius": ("Heat unit radius, cells", "Радиус теплового узла, клеток", "Радіус теплового вузла, клітинок"),
    "InletRadius_tooltip": (
        "Radiators this close to a heat unit with hot water work, three floors up and down.",
        "Радиаторы на таком расстоянии от теплового узла с горячей водой работают, на три этажа вверх и вниз.",
        "Радіатори на такій відстані від теплового вузла з гарячою водою працюють, на три поверхи вгору і вниз."),
    "TapClean": ("Water units give clean water", "Узлы водоснабжения дают чистую воду",
                 "Вузли водопостачання дають чисту воду"),
    "TapClean_tooltip": (
        "On: the sinks, toilets and baths get clean water. Off: river water as it is, to be boiled before drinking. Only a fixture with a tank of its own can hold river water: the ordinary ones of the map always give clean water.",
        "Включено — раковины, унитазы и ванны получают чистую воду. Выключено — речную как есть, её надо кипятить. Речную воду держит только сантехника со своим баком: обычная, что стоит на карте, всегда даёт чистую.",
        "Увімкнено — раковини, унітази й ванни отримують чисту воду. Вимкнено — річкову як є, її треба кип'ятити. Річкову воду тримає лише сантехніка з власним баком: звичайна, що стоїть на мапі, завжди дає чисту."),
    "TapRadius": ("Water unit radius, cells", "Радиус узла водоснабжения, клеток", "Радіус вузла водопостачання, клітинок"),
    "TapRadius_tooltip": (
        "Sinks, toilets and baths this close to a water unit are topped up from its tank, three floors up and down.",
        "Раковины, унитазы и ванны на таком расстоянии от узла водоснабжения доливаются из его бака, на три этажа вверх и вниз.",
        "Раковини, унітази й ванни на такій відстані від вузла водопостачання доливаються з його бака, на три поверхи вгору й вниз."),
    "TapCapacity": ("Water unit tank, litres", "Бак узла водоснабжения, литров", "Бак вузла водопостачання, літрів"),
    "TapCapacity_tooltip": (
        "The reserve a water unit keeps; the intake's water fills it at the intake's rate.",
        "Запас воды в узле; вода от водозабора наполняет его со скоростью водозабора.",
        "Запас води у вузлі; вода від водозабору наповнює його зі швидкістю водозабору."),
    "RadiatorTemp": ("Radiator temperature at full heat", "Температура радиатора на полной мощности",
                     "Температура радіатора на повній потужності"),
    "RadiatorTemp_tooltip": (
        "Air temperature right at the radiator. A vanilla fireplace is 35.",
        "Температура воздуха вплотную к радиатору. У ванильного камина 35.",
        "Температура повітря впритул до радіатора. У ванільного каміна 35."),
    "RadiatorRadius": ("Radiator radius, cells", "Радиус радиатора, клеток", "Радіус радіатора, клітинок"),
    "RadiatorRadius_tooltip": (
        "The heat fades to nothing at this distance. Walls and closed doors stop it.",
        "На этом расстоянии тепло сходит на нет. Стены и закрытые двери его не пропускают.",
        "На цій відстані тепло сходить нанівець. Стіни й зачинені двері його не пропускають."),
    "PetrolPerLitre": ("Fuel units per litre of petrol", "Единиц топлива за литр бензина",
                       "Одиниць палива за літр бензину"),
    "PetrolPerLitre_tooltip": (
        "0 - the boiler takes no petrol.",
        "0 — бензин в котельную не заливается.",
        "0 — бензин у котельню не заливається."),
    "FuelTable": ("Fuel table", "Таблица топлива", "Таблиця палива"),
    "FuelTable_tooltip": (
        "item:units pairs separated by semicolons. A drainable item (a propane tank) gives its units when full. An unreadable table is replaced with the default one.",
        "Пары предмет:единицы через точку с запятой. Расходуемый предмет (баллон пропана) даёт указанное при полной заправке. Нечитаемая таблица заменяется таблицей по умолчанию.",
        "Пари предмет:одиниці через крапку з комою. Витратний предмет (балон пропану) дає вказане при повній заправці. Нечитабельна таблиця замінюється типовою."),
}

for i, lang in enumerate(("EN", "RU", "UA")):
    folder = os.path.join(OUT, lang)
    os.makedirs(folder, exist_ok=True)
    ig = {"IGUI_DelHeat_" + k: v[i] for k, v in IG.items()}
    ig.update({k: v[i] for k, v in IG_PLAIN.items()})
    files = {
        "IG_UI.json": ig,
        "Sandbox.json": {"Sandbox_DelHeat" + ("_" + k if k else ""): v[i] for k, v in SANDBOX.items()},
        "ItemName.json": {k: v[i] for k, v in ITEMS.items()},
        "Recipes.json": {k: v[i] for k, v in RECIPES.items()},
        "Tooltip.json": {k: v[i] for k, v in TOOLTIPS.items()},
        "Moveables.json": {k: v[i] for k, v in MOVEABLES.items()},
    }
    for name, data in files.items():
        with open(os.path.join(folder, name), "w", encoding="utf-8", newline="\n") as f:
            f.write(json.dumps(data, ensure_ascii=False, indent="\t") + "\n")
print("written", len(IG) + len(IG_PLAIN), "IGUI,", len(SANDBOX), "sandbox,", len(ITEMS), "item,",
      len(RECIPES), "recipe,", len(TOOLTIPS), "tooltip keys x 3 languages")
