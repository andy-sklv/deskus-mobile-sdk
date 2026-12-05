package ru.deskus.messenger.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.border
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.layout.layout
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import ru.deskus.messenger.DeskusFormat
import ru.deskus.messenger.DeskusSection
import ru.deskus.messenger.DeskusTime
import ru.deskus.messenger.DeskusWidgetSettings

/** Действия окна, которые выходят за его пределы: закрыть, позвонить, открыть ссылку. */
internal class WindowActions(
    val close: () -> Unit,
    val call: () -> Unit,
    val openUrl: (String) -> Unit,
    val openPhone: (String) -> Unit,
    val openMail: (String) -> Unit,
    val copy: (String, String) -> Unit,
)

/** Мессенджеры виджета: ключ, подпись, действие и цвет знака. */
internal data class Messenger(val key: String, val label: String, val action: String, val color: Color)

internal val MESSENGERS = listOf(
    Messenger("telegram", "Telegram", "Написать в Telegram", Color(0xFF26A5E4)),
    Messenger("whatsapp", "WhatsApp", "Написать в WhatsApp", Color(0xFF25D366)),
    Messenger("max", "MAX", "Написать в MAX", Color(0xFF7B5CFA)),
    Messenger("vk", "ВКонтакте", "Написать во ВКонтакте", Color(0xFF0077FF)),
    Messenger("viber", "Viber", "Написать в Viber", Color(0xFF7360F2)),
)
internal val PROFILE_LINKS = listOf(
    Messenger("instagram", "Instagram", "Написать в Instagram", Color(0xFFE1306C)),
    Messenger("avito", "Авито", "Открыть профиль на Авито", Color(0xFF00AAFF)),
)

internal fun messengersOf(contacts: DeskusWidgetSettings.Contacts) = MESSENGERS.filter { contacts[it.key].isNotBlank() }

internal const val MESSENGERS_PROMISE = "Ответим в мессенджере — так быстрее, и переписка останется у вас в телефоне."

/** Кнопки мессенджеров «пилюлями». */
@OptIn(ExperimentalLayoutApi::class)
@Composable
internal fun MessengerPills(contacts: DeskusWidgetSettings.Contacts, list: List<Messenger>, actions: WindowActions) {
    val w = LocalW.current
    FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
        for (m in list) {
            Row(
                Modifier
                    .clip(RoundedCornerShape(999.dp))
                    .border(1.dp, w.border, RoundedCornerShape(999.dp))
                    .clickable(role = Role.Button) { DeskusFormat.messengerHref(m.key, contacts[m.key])?.let(actions.openUrl) }
                    .semantics { contentDescription = m.action }
                    .heightIn(min = 40.dp)
                    .padding(horizontal = 14.dp, vertical = 9.dp),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Box(Modifier.size(10.dp).clip(CircleShape).background(m.color))
                Spacer(Modifier.width(8.dp))
                Text(m.label, color = w.text, fontSize = 14.sp, fontWeight = FontWeight.Medium)
            }
        }
    }
}

/* ─────────── Главная ─────────── */

@Composable
internal fun HomeScreen(model: MessengerModel, actions: WindowActions) {
    val c = model.config ?: return
    val w = LocalW.current
    val home = c.widget.home
    val chatMode = model.chatMode
    val onlyMessengers = chatMode == "messengers"
    val recent = model.rows.firstOrNull { it.open }
    val messengers = if (home.messengers) messengersOf(c.widget.contacts) else emptyList()
    val team = model.teamShown
    val line = if (home.team) DeskusFormat.teamLine(team, model.teamLabel) else ""
    val kb = model.kb
    val showKb = home.kb && kb.status != KbState.Status.UNAVAILABLE && (kb.status != KbState.Status.READY || kb.articles.isNotEmpty())
    val top = kb.popular.mapNotNull { id -> kb.articles.firstOrNull { it.id == id } }.take(5)
    val messengersEarly = home.messengersPlacement == "inside"

    @Composable
    fun messengersCard() {
        if (messengers.isEmpty() || onlyMessengers) return
        WCard {
            Column(Modifier.padding(16.dp)) {
                Text("Удобнее в мессенджере?", color = w.text, fontSize = 15.sp, fontWeight = FontWeight.SemiBold)
                Text("Ответим там же — в привычном приложении", color = w.muted, fontSize = 13.sp, modifier = Modifier.padding(top = 2.dp, bottom = 12.dp))
                MessengerPills(c.widget.contacts, messengers, actions)
            }
        }
    }

    Column(Modifier.fillMaxSize().background(w.canvas).verticalScroll(rememberScrollState())) {
        // Шапка в цвете бренда.
        Column(
            Modifier
                .fillMaxWidth()
                .background(Brush.verticalGradient(listOf(w.primary, w.primary2)))
                .padding(start = 20.dp, end = 8.dp, top = 12.dp, bottom = 40.dp),
        ) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                LogoMark(model.brandName, c.widget.logoText, model.logoUrl, onColor = true)
                Spacer(Modifier.weight(1f))
                TeamStack(team, size = 30.dp, ring = Color.White.copy(alpha = 0.92f))
                IconBtn(WIcons.close, "Закрыть чат", actions.close, tint = w.onPrimary)
            }
            Spacer(Modifier.height(22.dp))
            Text(
                home.title.trim().ifEmpty { "Здравствуйте 👋" },
                color = w.onPrimary,
                fontSize = 26.sp,
                fontWeight = FontWeight.Bold,
                lineHeight = 31.sp,
                modifier = Modifier.padding(end = 12.dp).semantics { heading() },
            )
            if (home.subtitle.isNotBlank()) {
                Text(home.subtitle, color = w.onPrimary.copy(alpha = 0.86f), fontSize = 15.sp, modifier = Modifier.padding(top = 6.dp, end = 12.dp))
            }
            if (line.isNotEmpty()) {
                Text(line, color = w.onPrimary.copy(alpha = 0.8f), fontSize = 13.sp, modifier = Modifier.padding(top = 10.dp, end = 12.dp))
            }
        }

        Column(
            Modifier.padding(horizontal = 14.dp).liftOver(24.dp),
            verticalArrangement = Arrangement.spacedBy(10.dp),
        ) {
            if (recent != null && !onlyMessengers) {
                CardButton(
                    title = "Продолжить разговор",
                    subtitle = recent.previewLine.ifEmpty { recent.title },
                    onClick = { model.openConversation(recent.id) },
                    leading = { PersonAvatar(recent.operator, 40.dp, presence = !model.offline && recent.operator?.online == true, fallbackName = model.brandName, fallbackAvatar = model.logoUrl) },
                    trailing = {
                        if (recent.unread > 0) UnreadBadge(recent.unread) else WIcon(WIcons.chevronRight, null, tint = w.subtle, size = 18.dp)
                    },
                )
            }
            if (onlyMessengers) {
                WCard {
                    Column(Modifier.padding(16.dp)) {
                        Text("Напишите нам в мессенджер", color = w.text, fontSize = 15.sp, fontWeight = FontWeight.SemiBold)
                        Text(
                            if (model.offline) c.widget.dialog.offlineText.ifBlank { MESSENGERS_PROMISE } else MESSENGERS_PROMISE,
                            color = w.muted, fontSize = 13.sp, modifier = Modifier.padding(top = 2.dp, bottom = 12.dp),
                        )
                        MessengerPills(c.widget.contacts, messengersOf(c.widget.contacts), actions)
                    }
                }
            } else {
                CardButton(
                    title = if (chatMode == "form") "Оставить заявку" else "Напишите нам",
                    subtitle = model.promise,
                    dot = if (model.offline) DotState.OFF else DotState.ON,
                    onClick = { model.openConversation(null) },
                    trailing = { CardIcon(WIcons.send) },
                )
            }
            val callMode = model.callMode
            if (callMode != null) {
                CardButton(
                    title = if (callMode == "callback") "Заказать обратный звонок" else "Позвонить",
                    subtitle = when (callMode) {
                        "callback" -> "Сейчас некому ответить — перезвоним вам"
                        "queue" -> "Все операторы заняты — можно подождать на линии"
                        else -> "Голосовой звонок прямо из приложения"
                    },
                    onClick = actions.call,
                    trailing = { CardIcon(WIcons.phone) },
                )
            }
            if (messengersEarly) messengersCard()
            if (showKb) {
                WCard {
                    Column(Modifier.padding(vertical = 12.dp)) {
                        Row(
                            Modifier
                                .padding(horizontal = 12.dp)
                                .fillMaxWidth()
                                .clip(RoundedCornerShape(12.dp))
                                .background(w.canvas)
                                .clickable(role = Role.Button, onClickLabel = "Открыть поиск по статьям") { model.openSection(DeskusSection.HELP) }
                                .heightIn(min = 46.dp)
                                .padding(horizontal = 14.dp),
                            verticalAlignment = Alignment.CenterVertically,
                        ) {
                            Text("Поиск ответа", color = w.muted, fontSize = 15.sp, modifier = Modifier.weight(1f))
                            WIcon(WIcons.search, null, tint = w.ink, size = 18.dp)
                        }
                        if (kb.status == KbState.Status.LOADING || kb.status == KbState.Status.IDLE) {
                            Column(Modifier.padding(horizontal = 16.dp, vertical = 8.dp)) {
                                Skeleton(0.72f)
                                Skeleton(0.58f)
                                Skeleton(0.64f)
                            }
                        } else {
                            for (a in top) {
                                Row(
                                    Modifier
                                        .fillMaxWidth()
                                        .clickable(role = Role.Button) { model.openArticle(a.id) }
                                        .heightIn(min = 44.dp)
                                        .padding(horizontal = 16.dp, vertical = 10.dp),
                                    verticalAlignment = Alignment.CenterVertically,
                                ) {
                                    Text(a.title, color = w.text, fontSize = 14.5.sp, maxLines = 2, overflow = TextOverflow.Ellipsis, modifier = Modifier.weight(1f))
                                    WIcon(WIcons.chevronRight, null, tint = w.subtle, size = 16.dp)
                                }
                            }
                        }
                    }
                }
            }
            if (home.contacts && c.widget.contacts.any) {
                val schedule = model.schedule
                CardButton(
                    title = "Контакты и время работы",
                    subtitle = if (model.offline) {
                        schedule.openAt?.let { "Сейчас закрыто · откроемся $it" } ?: "Сейчас закрыто"
                    } else {
                        "Сейчас открыто · сегодня ${schedule.todayHours ?: "без перерыва"}"
                    },
                    dot = if (model.offline) DotState.OFF else DotState.ON,
                    onClick = { model.openSection(DeskusSection.CONTACTS) },
                    trailing = { CardIcon(WIcons.clock) },
                )
            }
            if (!messengersEarly) messengersCard()
            if (c.widget.branding) {
                Text(
                    "Работает на Дескус",
                    color = w.subtle,
                    fontSize = 12.sp,
                    textAlign = TextAlign.Center,
                    modifier = Modifier
                        .fillMaxWidth()
                        .clip(RoundedCornerShape(8.dp))
                        .clickable(role = Role.Button) { actions.openUrl("https://deskus.ru") }
                        .padding(vertical = 12.dp),
                )
            } else {
                Spacer(Modifier.height(12.dp))
            }
        }
    }
}

/** Карточки наезжают на шапку, как в виджете: сдвиг вверх без пустоты снизу. */
private fun Modifier.liftOver(dy: Dp): Modifier = this.layout { measurable, constraints ->
    val placeable = measurable.measure(constraints)
    val shift = dy.roundToPx()
    layout(placeable.width, (placeable.height - shift).coerceAtLeast(0)) { placeable.place(0, -shift) }
}

@Composable
internal fun UnreadBadge(count: Int) {
    val w = LocalW.current
    Box(
        Modifier
            .heightIn(min = 20.dp)
            .clip(RoundedCornerShape(999.dp))
            .background(w.danger)
            .padding(horizontal = 6.dp, vertical = 1.dp)
            .semantics { contentDescription = "Непрочитанных: $count" },
        contentAlignment = Alignment.Center,
    ) {
        Text(if (count > 9) "9+" else count.toString(), color = Color.White, fontSize = 11.5.sp, fontWeight = FontWeight.Bold)
    }
}

/* ─────────── Сообщения ─────────── */

@Composable
internal fun MessagesScreen(model: MessengerModel, actions: WindowActions, onBack: (() -> Unit)?) {
    val c = model.config ?: return
    val w = LocalW.current
    val limit = c.widget.dialog.historyLimit
    val rows = model.rows.take(limit)
    Box(Modifier.fillMaxSize().background(w.bg)) {
        Column(Modifier.fillMaxSize()) {
            ViewHead("Сообщения", onBack, actions.close)
            when {
                model.rowsLoading && rows.isEmpty() -> Column(Modifier.padding(20.dp)) {
                    Skeleton(0.7f)
                    Skeleton(0.54f)
                    Skeleton(0.62f)
                }
                rows.isEmpty() -> EmptyNote(
                    "Сообщений пока нет",
                    "Напишите нам — ответим здесь, а историю вы найдёте в этом разделе.",
                    icon = WIcons.messages,
                )
                else -> LazyColumn(Modifier.fillMaxSize(), contentPadding = androidx.compose.foundation.layout.PaddingValues(bottom = 96.dp)) {
                    itemsIndexed(rows, key = { _, r -> r.id }) { _, r ->
                        val stamp = DeskusTime.shortStamp(r.updatedAt, model.now)
                        val who = r.operator?.short ?: model.brandName
                        val label = buildString {
                            append(r.previewLine.ifEmpty { r.title })
                            append(". ")
                            append("$who, $stamp")
                            if (!r.open) append(", завершён")
                            if (r.unread > 0) append(", есть непрочитанные")
                        }
                        Row(
                            Modifier
                                .fillMaxWidth()
                                .clickable(role = Role.Button) { model.openConversation(r.id) }
                                .semantics(mergeDescendants = true) { contentDescription = label }
                                .padding(horizontal = 16.dp, vertical = 12.dp),
                            verticalAlignment = Alignment.CenterVertically,
                        ) {
                            PersonAvatar(r.operator, 40.dp, presence = r.open && !model.offline && r.operator?.online == true, fallbackName = model.brandName, fallbackAvatar = model.logoUrl)
                            Spacer(Modifier.width(12.dp))
                            Column(Modifier.weight(1f)) {
                                Text(
                                    r.previewLine.ifEmpty { r.title },
                                    color = w.text,
                                    fontSize = 14.5.sp,
                                    fontWeight = if (r.unread > 0) FontWeight.SemiBold else FontWeight.Normal,
                                    maxLines = 1,
                                    overflow = TextOverflow.Ellipsis,
                                )
                                Row(verticalAlignment = Alignment.CenterVertically, modifier = Modifier.padding(top = 2.dp)) {
                                    Text(
                                        "$who · $stamp" + if (!r.open) " · завершён" else "",
                                        color = w.muted, fontSize = 12.5.sp, maxLines = 1, overflow = TextOverflow.Ellipsis, modifier = Modifier.weight(1f),
                                    )
                                    if (!r.open && r.rating != null) {
                                        Icon(WIcons.star, null, Modifier.size(12.dp), tint = w.star)
                                        Text(r.rating.toString(), color = w.star, fontSize = 12.5.sp, fontWeight = FontWeight.SemiBold)
                                    }
                                }
                            }
                            if (r.unread > 0) {
                                Spacer(Modifier.width(8.dp))
                                Box(Modifier.size(9.dp).clip(CircleShape).background(w.primary))
                            }
                        }
                    }
                    item {
                        Text(
                            "Здесь " + (if (limit == 1) "последний разговор" else "последние $limit ${DeskusFormat.plural(limit, "разговор", "разговора", "разговоров")}") +
                                " — вся переписка хранится у «${model.brandName}».",
                            color = w.subtle, fontSize = 12.sp, textAlign = TextAlign.Center,
                            modifier = Modifier.fillMaxWidth().padding(horizontal = 24.dp, vertical = 16.dp),
                        )
                    }
                }
            }
        }
        if (model.canWrite) {
            PrimaryButton(
                // Как у виджета (MessagesView): «Написать нам» со значком отправки.
                if (model.chatMode == "form") "Оставить заявку" else "Написать нам",
                { model.openConversation(null) },
                modifier = Modifier.align(Alignment.BottomCenter).padding(bottom = 20.dp),
                icon = WIcons.send,
            )
        }
    }
}

/* ─────────── Контакты ─────────── */

@OptIn(ExperimentalLayoutApi::class)
@Composable
internal fun ContactsScreen(model: MessengerModel, actions: WindowActions, onBack: (() -> Unit)?) {
    val c = model.config ?: return
    val w = LocalW.current
    val contacts = c.widget.contacts
    val schedule = model.schedule
    Column(Modifier.fillMaxSize().background(w.canvas)) {
        ViewHead("Контакты", onBack, actions.close)
        Column(Modifier.verticalScroll(rememberScrollState()).padding(14.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
            val rows = listOf(
                Triple("phone", "Телефон", contacts.phone),
                Triple("email", "Почта", contacts.email),
                Triple("address", "Адрес", contacts.address),
            ).filter { it.third.isNotBlank() }
            if (rows.isNotEmpty()) {
                WCard {
                    Column {
                        for ((key, label, value) in rows) {
                            Row(
                                Modifier
                                    .fillMaxWidth()
                                    .clickable(role = Role.Button) {
                                        when (key) {
                                            "phone" -> actions.openPhone(value)
                                            "email" -> actions.openMail(value)
                                            else -> actions.copy(value, "Адрес скопирован")
                                        }
                                    }
                                    .semantics(mergeDescendants = true) {
                                        contentDescription = "$label: $value. " + when (key) {
                                            "phone" -> "Позвонить"
                                            "email" -> "Написать письмо"
                                            else -> "Скопировать"
                                        }
                                    }
                                    .padding(horizontal = 16.dp, vertical = 12.dp),
                                verticalAlignment = Alignment.CenterVertically,
                            ) {
                                Box(Modifier.size(36.dp).clip(CircleShape).background(w.primarySoft), contentAlignment = Alignment.Center) {
                                    WIcon(
                                        when (key) {
                                            "phone" -> WIcons.phone
                                            "email" -> WIcons.mail
                                            else -> WIcons.pin
                                        },
                                        null, tint = w.ink, size = 18.dp,
                                    )
                                }
                                Spacer(Modifier.width(12.dp))
                                Column(Modifier.weight(1f)) {
                                    Text(label, color = w.muted, fontSize = 12.sp)
                                    Text(value, color = w.text, fontSize = 14.5.sp, fontWeight = FontWeight.Medium)
                                }
                            }
                        }
                    }
                }
            }
            if (schedule.week.isNotEmpty()) {
                WCard {
                    Column(Modifier.padding(bottom = 8.dp)) {
                        Row(Modifier.padding(start = 16.dp, end = 16.dp, top = 14.dp, bottom = 10.dp), verticalAlignment = Alignment.CenterVertically) {
                            WIcon(WIcons.clock, null, tint = w.ink, size = 18.dp)
                            Spacer(Modifier.width(10.dp))
                            Column(Modifier.weight(1f)) {
                                Text("Время работы", color = w.text, fontSize = 15.sp, fontWeight = FontWeight.SemiBold)
                                if (schedule.viewerTime) Text("по вашему времени", color = w.muted, fontSize = 12.sp)
                            }
                            Row(
                                Modifier
                                    .clip(RoundedCornerShape(999.dp))
                                    .background(if (model.offline) w.bubble else w.success.copy(alpha = 0.12f))
                                    .padding(horizontal = 10.dp, vertical = 4.dp),
                                verticalAlignment = Alignment.CenterVertically,
                            ) {
                                Dot(if (model.offline) DotState.OFF else DotState.ON, 6.dp)
                                Spacer(Modifier.width(6.dp))
                                Text(if (model.offline) "Сейчас закрыто" else "Сейчас открыто", color = if (model.offline) w.muted else w.success, fontSize = 12.sp, fontWeight = FontWeight.SemiBold)
                            }
                        }
                        for (d in schedule.week) {
                            Row(
                                Modifier
                                    .fillMaxWidth()
                                    .background(if (d.today) w.primarySoft else Color.Transparent)
                                    .padding(horizontal = 16.dp, vertical = 7.dp),
                            ) {
                                Text(d.day + if (d.today) " · сегодня" else "", color = w.text, fontSize = 14.sp, fontWeight = if (d.today) FontWeight.SemiBold else FontWeight.Normal, modifier = Modifier.weight(1f))
                                Text(d.hours ?: "Выходной", color = if (d.hours == null) w.muted else w.text, fontSize = 14.sp)
                            }
                        }
                    }
                }
            }
            val list = messengersOf(contacts) + PROFILE_LINKS.filter { contacts[it.key].isNotBlank() }
            if (list.isNotEmpty()) {
                WCard {
                    Column(Modifier.padding(16.dp)) {
                        Eyebrow("Написать в мессенджер")
                        Spacer(Modifier.height(10.dp))
                        MessengerPills(contacts, list, actions)
                    }
                }
            }
        }
    }
}
