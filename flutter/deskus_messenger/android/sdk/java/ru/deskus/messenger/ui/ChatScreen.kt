package ru.deskus.messenger.ui

import android.net.Uri
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.PickVisualMediaRequest
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.animation.core.LinearEasing
import androidx.compose.animation.core.RepeatMode
import androidx.compose.animation.core.animateFloat
import androidx.compose.animation.core.infiniteRepeatable
import androidx.compose.animation.core.rememberInfiniteTransition
import androidx.compose.animation.core.tween
import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.gestures.detectTransformGestures
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateListOf
import androidx.compose.runtime.mutableStateMapOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.runtime.snapshotFlow
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.window.Dialog
import androidx.compose.ui.window.DialogProperties
import kotlinx.coroutines.flow.distinctUntilChanged
import kotlinx.coroutines.flow.filter
import kotlinx.coroutines.launch
import ru.deskus.messenger.Deskus
import ru.deskus.messenger.DeskusAttachment
import ru.deskus.messenger.DeskusFormField
import ru.deskus.messenger.DeskusFormat
import ru.deskus.messenger.DeskusMessage
import ru.deskus.messenger.DeskusQuote
import ru.deskus.messenger.DeskusTime

private const val MESSAGE_LIMIT = 2000
private const val PAGE = 60

private val EMOJI_SCALE = listOf(1 to "😞" to "Ужасно", 2 to "😕" to "Плохо", 3 to "😐" to "Нормально", 4 to "🙂" to "Хорошо", 5 to "😍" to "Отлично")

/** Строка ленты: группа сообщений, событие, карточка формы… */
private sealed class Item(val key: String) {
    class Intro : Item("intro")
    class Greeting : Item("greeting")
    class Messengers : Item("messengers")
    class RequestForm(done: Boolean) : Item(if (done) "form-done" else "form")
    class Prechat(val done: Boolean, k: String) : Item(k)
    class Day(val label: String, k: String) : Item("day-$k")
    class Group(val messages: List<DeskusMessage>, val showStatus: Boolean) : Item("g-" + messages.first().id)
    class Auto(val variant: String?, k: String) : Item(k)
    class Event(val message: DeskusMessage) : Item("e-" + message.id)
    class Consent : Item("consent")
    class ConsentAccepted : Item("consent-ok")
    class Rating : Item("rating")
    class Typing : Item("typing")
    class Earlier(val hidden: Int) : Item("earlier")
}

/** Лента, как Thread виджета: вступление, приветствие, формы, группы, события, оценка, «печатает». */
private fun buildItems(model: MessengerModel, visible: List<DeskusMessage>, hidden: Int, consentGiven: Boolean): List<Item> {
    val c = model.config ?: return emptyList()
    val chat = model.chat
    val chatMode = model.chatMode
    val dialog = c.widget.dialog
    val askBefore = dialog.askContacts == "before"
    val prechat = model.prechatShown
    val isNew = chat.convId == null
    val out = ArrayList<Item>()
    if (isNew) out.add(Item.Intro())
    if (chatMode == "messengers") {
        out.add(Item.Messengers())
        return out
    }
    if (isNew && chatMode != "form" && !model.offline) out.add(Item.Greeting())
    if (chatMode == "form" && !chat.formSent) out.add(Item.RequestForm(false))
    if (prechat == Prechat.FORM && askBefore && chatMode != "form") out.add(Item.Prechat(false, "pre"))
    if (prechat == Prechat.DONE && askBefore && chatMode != "form" && isNew) out.add(Item.Prechat(true, "pre-done"))
    if (hidden > 0) out.add(Item.Earlier(hidden))

    val lastVisitor = chat.messages.indexOfLast { it.mine }.let { if (it >= 0) chat.messages[it].id else null }
    var group = ArrayList<DeskusMessage>()
    var prechatPlaced = askBefore
    var lastDay = ""
    fun flush() {
        if (group.isEmpty()) return
        out.add(Item.Group(group, group.first().mine && group.last().id == lastVisitor))
        group = ArrayList()
    }
    for (m in visible) {
        val day = DeskusTime.dayKey(m.at)
        if (day.isNotEmpty() && day != lastDay) {
            flush()
            out.add(Item.Day(DeskusTime.dayLabel(m.at), day))
            lastDay = day
        }
        when (m.kind) {
            DeskusMessage.Kind.TEXT -> {
                val prev = group.lastOrNull()
                if (prev != null && (prev.from != m.from || (prev.author?.name ?: "") != (m.author?.name ?: "") || prev.ai != m.ai)) flush()
                group.add(m)
            }
            DeskusMessage.Kind.AUTO -> {
                flush()
                out.add(Item.Auto(m.autoVariant, m.id))
                if (!prechatPlaced && (prechat == Prechat.FORM || prechat == Prechat.DONE) && chatMode != "form") {
                    out.add(Item.Prechat(prechat == Prechat.DONE, "pre"))
                    prechatPlaced = true
                }
            }
            DeskusMessage.Kind.EVENT -> {
                flush()
                out.add(Item.Event(m))
            }
        }
    }
    flush()
    if (!prechatPlaced && (prechat == Prechat.FORM || prechat == Prechat.DONE) && chatMode != "form") out.add(Item.Prechat(prechat == Prechat.DONE, "pre"))
    if (prechat == Prechat.CONSENT) out.add(Item.Consent()) else if (consentGiven && lastVisitor == null) out.add(Item.ConsentAccepted())
    if (chatMode == "form" && chat.formSent) out.add(Item.RequestForm(true))
    if (chat.closed && (dialog.rating || chat.rating.sent)) out.add(Item.Rating())
    if (chat.typing && !chat.closed) out.add(Item.Typing())
    return out
}

@Composable
internal fun ChatScreen(model: MessengerModel, actions: WindowActions, onBack: (() -> Unit)?) {
    val c = model.config ?: return
    val w = LocalW.current
    val chat = model.chat
    val listState = rememberLazyListState()
    var replyTo by remember(chat.sessionId) { mutableStateOf<Pair<DeskusQuote, String?>?>(null) }
    var pageSize by remember(chat.sessionId) { mutableIntStateOf(PAGE) }
    var consentGiven by remember(chat.sessionId) { mutableStateOf(false) }
    var viewer by remember { mutableStateOf<DeskusAttachment?>(null) }
    var doc by remember { mutableStateOf<String?>(null) }
    val hidden = (chat.messages.size - pageSize).coerceAtLeast(0)
    val visible = if (hidden > 0) chat.messages.subList(hidden, chat.messages.size) else chat.messages
    val items = buildItems(model, visible, hidden, consentGiven)
    // Ключи строк — без повторов, даже если часы телефона сбиты и день встретился дважды.
    val keys = remember(items) {
        val seen = HashMap<String, Int>()
        items.map { item ->
            val n = (seen[item.key] ?: 0) + 1
            seen[item.key] = n
            if (n == 1) item.key else "${item.key}#$n"
        }
    }

    var settled by remember(chat.sessionId) { mutableStateOf(false) }
    // Новое внизу — прокрутить к нему.
    LaunchedEffect(chat.sessionId, chat.messages.size, chat.typing, model.prechatShown, chat.rating.score, chat.rating.effort, chat.rating.sent, chat.formSent, chat.closed) {
        if (items.isNotEmpty()) {
            if (settled) listState.animateScrollToItem(items.size - 1) else listState.scrollToItem(items.size - 1)
            if (chat.messages.isNotEmpty()) settled = true
        }
    }
    // Долистали до начала — показать сообщения раньше (после первой прокрутки вниз).
    LaunchedEffect(listState, chat.sessionId, settled) {
        if (!settled) return@LaunchedEffect
        snapshotFlow { listState.firstVisibleItemIndex == 0 && listState.layoutInfo.totalItemsCount > 0 }
            .distinctUntilChanged()
            .filter { it }
            .collect { if (model.chat.messages.size > pageSize) pageSize += PAGE }
    }

    Column(Modifier.fillMaxSize().background(w.bg)) {
        ChatHeader(model, actions, onBack)
        if (model.offline && model.chatMode == "message" && !chat.closed) {
            val email = c.widget.dialog.askContacts != "never" && c.widget.dialog.askEmail
            Row(
                Modifier.fillMaxWidth().background(w.canvas).padding(horizontal = 16.dp, vertical = 10.dp),
                verticalAlignment = Alignment.Top,
            ) {
                WIcon(WIcons.moon, null, tint = w.muted, size = 16.dp)
                Spacer(Modifier.width(8.dp))
                Text(
                    "Сейчас мы не на связи — ответим ${model.schedule.answerAt ?: "в рабочее время"}. Сообщение дойдёт, ответ придёт сюда" + (if (email) " и на почту" else "") + ".",
                    color = w.muted, fontSize = 13.sp,
                )
            }
        }
        Box(Modifier.weight(1f).fillMaxWidth()) {
            if (chat.loading && chat.messages.isEmpty()) {
                Column(Modifier.padding(16.dp)) {
                    Skeleton(0.6f, 36.dp)
                    Row { Spacer(Modifier.weight(1f)); Box(Modifier.fillMaxWidth(0.44f)) { Skeleton(1f, 36.dp) } }
                    Skeleton(0.52f, 36.dp)
                }
            } else {
                LazyColumn(Modifier.fillMaxSize(), state = listState, contentPadding = androidx.compose.foundation.layout.PaddingValues(horizontal = 12.dp, vertical = 12.dp)) {
                    items(items.size, key = { keys[it] }) { index ->
                        when (val item = items[index]) {
                            is Item.Intro -> Intro(model)
                            is Item.Greeting -> Greeting(model)
                            is Item.Messengers -> MessengersCard(model, actions)
                            is Item.RequestForm -> RequestForm(model) { doc = it }
                            is Item.Prechat -> PrechatForm(model, item.done) { doc = it }
                            is Item.Day -> DayLabel(item.label)
                            is Item.Group -> MessageGroup(
                                model, item.messages, item.showStatus,
                                onReply = { quote, id -> if (!chat.closed) replyTo = quote to id },
                                onOpen = { a -> if (a.kind == DeskusAttachment.Kind.FILE) a.url?.let { actions.openUrl(Deskus.client?.absolute(it) ?: it) } else viewer = a },
                            )
                            is Item.Auto -> AutoReply(model, item.variant)
                            is Item.Event -> EventLine(item.message)
                            is Item.Consent -> ConsentOnly(model, onAccepted = { consentGiven = true }) { doc = it }
                            is Item.ConsentAccepted -> DoneNote("Согласия приняты. Теперь напишите ваш вопрос.")
                            is Item.Rating -> RatingCard(model)
                            is Item.Typing -> TypingRow(model)
                            is Item.Earlier -> TextLink("Показать сообщения раньше (${item.hidden})") { pageSize += PAGE }
                        }
                    }
                }
            }
        }
        when {
            chat.closed -> Box(Modifier.fillMaxWidth().padding(12.dp)) {
                PrimaryButton("Начать новый разговор", { model.openConversation(null) }, Modifier.fillMaxWidth(), icon = WIcons.messagePlus)
            }
            model.chatMode == "form" || model.chatMode == "messengers" -> Unit
            else -> Composer(model, replyTo, onCancelReply = { replyTo = null })
        }
    }

    viewer?.let { a -> ImageViewer(a, onClose = { viewer = null }, onOpen = { url -> actions.openUrl(url) }) }
    doc?.let { which -> DocSheet(model, which) { doc = null } }
}

/* ─────────── шапка ─────────── */

@Composable
private fun ChatHeader(model: MessengerModel, actions: WindowActions, onBack: (() -> Unit)?) {
    val c = model.config ?: return
    val w = LocalW.current
    val chat = model.chat
    val op = chat.operator
    var menu by remember { mutableStateOf(false) }
    val status = when {
        model.offline -> "Не в сети · ответим " + (model.schedule.answerAt ?: "в рабочее время")
        model.chatMode == "form" -> "Ответим на почту в рабочее время"
        op != null -> if (op.online == false) "Ответит, как только вернётся" else model.operatorStatus
        else -> model.promise.replace("Обычно отвечаем в течение", "Отвечаем в течение")
    }
    val callable = model.callMode != null && (model.chatMode == "chat" || model.chatMode == "message")
    val hasMessages = chat.messages.any { it.kind == DeskusMessage.Kind.TEXT }
    val canEnd = !chat.closed && hasMessages && model.chatMode != "form" && chat.convId != null
    val chatOnly = model.isChatOnly()
    Row(
        Modifier.fillMaxWidth().background(w.bg).padding(horizontal = 4.dp, vertical = 6.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        if (onBack != null) IconBtn(WIcons.back, if (chatOnly) "К разговорам" else "Назад", onBack) else Spacer(Modifier.width(12.dp))
        Row(Modifier.weight(1f).semantics(mergeDescendants = true) { }, verticalAlignment = Alignment.CenterVertically) {
            if (op != null) {
                PersonAvatar(op, 38.dp, presence = !model.offline && op.online != false)
            } else {
                LogoMark(model.brandName, c.widget.logoText, model.logoUrl, size = 38.dp)
            }
            Spacer(Modifier.width(10.dp))
            Column {
                Text(
                    if (op != null) "${op.short} · ${model.brandName}" else model.brandName,
                    color = w.text, fontSize = 15.sp, fontWeight = FontWeight.SemiBold, maxLines = 1, overflow = TextOverflow.Ellipsis,
                )
                Row(verticalAlignment = Alignment.CenterVertically) {
                    if (model.offline || op != null) {
                        Dot(if (model.offline || op?.online == false) DotState.OFF else DotState.ON, 7.dp)
                        Spacer(Modifier.width(5.dp))
                    }
                    Text(status, color = w.muted, fontSize = 12.5.sp, maxLines = 1, overflow = TextOverflow.Ellipsis)
                }
            }
        }
        if (callable) IconBtn(WIcons.phone, if (model.callMode == "callback") "Заказать обратный звонок" else "Позвонить", actions.call, tint = w.ink)
        Box {
            IconBtn(WIcons.dots, "Ещё действия", { menu = true })
            DropdownMenu(expanded = menu, onDismissRequest = { menu = false }) {
                if (chatOnly && model.rows.size > 1) {
                    DropdownMenuItem(text = { Text("Все разговоры") }, leadingIcon = { WIcon(WIcons.messages, null, size = 18.dp) }, onClick = {
                        menu = false
                        model.showAll()
                    })
                }
                DropdownMenuItem(text = { Text("Новый разговор") }, leadingIcon = { WIcon(WIcons.messagePlus, null, size = 18.dp) }, onClick = {
                    menu = false
                    model.openConversation(null)
                })
                if (canEnd) {
                    DropdownMenuItem(text = { Text("Завершить разговор") }, leadingIcon = { WIcon(WIcons.circleCheck, null, size = 18.dp) }, onClick = {
                        menu = false
                        model.endConversation()
                    })
                }
            }
        }
        IconBtn(WIcons.close, "Закрыть чат", actions.close)
    }
    Box(Modifier.fillMaxWidth().height(1.dp).background(w.border))
}

/* ─────────── строки ленты ─────────── */

@Composable
private fun Intro(model: MessengerModel) {
    val c = model.config ?: return
    val w = LocalW.current
    Column(Modifier.fillMaxWidth().padding(top = 12.dp, bottom = 18.dp), horizontalAlignment = Alignment.CenterHorizontally) {
        if (model.teamShown.isNotEmpty()) TeamStack(model.teamShown, size = 44.dp) else LogoMark(model.brandName, c.widget.logoText, model.logoUrl, size = 52.dp)
        Text(model.brandName, color = w.text, fontSize = 17.sp, fontWeight = FontWeight.SemiBold, modifier = Modifier.padding(top = 10.dp))
        Text(model.promise, color = w.muted, fontSize = 13.sp, textAlign = TextAlign.Center, modifier = Modifier.padding(top = 2.dp, start = 24.dp, end = 24.dp))
    }
}

@Composable
private fun Greeting(model: MessengerModel) {
    val c = model.config ?: return
    val w = LocalW.current
    val name = model.chat.operator?.short ?: model.teamShown.firstOrNull()?.short ?: model.brandName
    val text = c.widget.dialog.greeting.replace("{name}", name)
    if (text.isBlank()) return
    Column(Modifier.padding(bottom = 8.dp)) {
        Row(verticalAlignment = Alignment.Bottom) {
            LogoMark(model.brandName, c.widget.logoText, model.logoUrl, size = 28.dp)
            Spacer(Modifier.width(8.dp))
            Bubble(mine = false, first = true) { Text(text, color = w.text, fontSize = 15.sp, lineHeight = 21.sp) }
        }
        Text("${model.brandName} · приветствие", color = w.subtle, fontSize = 11.5.sp, modifier = Modifier.padding(start = 40.dp, top = 4.dp))
    }
}

@Composable
private fun MessengersCard(model: MessengerModel, actions: WindowActions) {
    val c = model.config ?: return
    val w = LocalW.current
    InlineCard {
        Text("Напишите нам в мессенджер", color = w.text, fontSize = 15.sp, fontWeight = FontWeight.SemiBold)
        Text(
            if (model.offline) c.widget.dialog.offlineText.ifBlank { MESSENGERS_PROMISE } else MESSENGERS_PROMISE,
            color = w.muted, fontSize = 13.5.sp, modifier = Modifier.padding(top = 4.dp, bottom = 12.dp),
        )
        MessengerPills(c.widget.contacts, messengersOf(c.widget.contacts), actions)
    }
}

@Composable
private fun DayLabel(label: String) {
    Text(label, color = LocalW.current.subtle, fontSize = 12.sp, textAlign = TextAlign.Center, modifier = Modifier.fillMaxWidth().padding(vertical = 10.dp))
}

@Composable
private fun EventLine(m: DeskusMessage) {
    val time = DeskusTime.clock(m.at)
    Text(
        m.text + if (time.isNotEmpty()) " · $time" else "",
        color = LocalW.current.subtle, fontSize = 12.sp, textAlign = TextAlign.Center,
        modifier = Modifier.fillMaxWidth().padding(vertical = 8.dp, horizontal = 24.dp),
    )
}

@Composable
private fun AutoReply(model: MessengerModel, variant: String?) {
    val c = model.config ?: return
    val w = LocalW.current
    val text = if (variant == "offline") c.widget.dialog.offlineText else c.widget.dialog.afterSend
    if (text.isBlank()) return
    Row(
        Modifier
            .padding(vertical = 8.dp)
            .fillMaxWidth()
            .clip(RoundedCornerShape(12.dp))
            .background(w.canvas)
            .padding(horizontal = 12.dp, vertical = 10.dp)
            .semantics { liveRegion = LiveRegionMode.Polite },
        verticalAlignment = Alignment.Top,
    ) {
        WIcon(WIcons.info, null, tint = w.muted, size = 15.dp)
        Spacer(Modifier.width(8.dp))
        Text(text, color = w.muted, fontSize = 13.5.sp)
    }
}

@Composable
private fun DoneNote(text: String) {
    val w = LocalW.current
    Row(
        Modifier
            .padding(vertical = 8.dp)
            .fillMaxWidth()
            .clip(RoundedCornerShape(12.dp))
            .background(w.success.copy(alpha = 0.1f))
            .padding(horizontal = 12.dp, vertical = 10.dp)
            .semantics { liveRegion = LiveRegionMode.Polite },
        verticalAlignment = Alignment.CenterVertically,
    ) {
        WIcon(WIcons.circleCheck, null, tint = w.success, size = 17.dp)
        Spacer(Modifier.width(8.dp))
        Text(text, color = w.text, fontSize = 13.5.sp)
    }
}

@Composable
private fun TextLink(text: String, onClick: () -> Unit) {
    val w = LocalW.current
    Text(
        text, color = w.ink, fontSize = 13.sp, fontWeight = FontWeight.Medium, textAlign = TextAlign.Center,
        modifier = Modifier.fillMaxWidth().clip(RoundedCornerShape(8.dp)).clickable(role = Role.Button, onClick = onClick).padding(10.dp),
    )
}

@Composable
private fun InlineCard(content: @Composable () -> Unit) {
    val w = LocalW.current
    val shape = RoundedCornerShape(16.dp)
    Column(
        Modifier
            .padding(vertical = 8.dp)
            .fillMaxWidth()
            .clip(shape)
            .background(w.bg)
            .border(1.dp, w.border, shape)
            .padding(16.dp),
    ) { content() }
}

/* ─────────── пузыри ─────────── */

@Composable
private fun Bubble(mine: Boolean, first: Boolean, modifier: Modifier = Modifier, content: @Composable () -> Unit) {
    val w = LocalW.current
    val shape = if (mine) {
        RoundedCornerShape(topStart = 18.dp, topEnd = if (first) 18.dp else 6.dp, bottomEnd = 6.dp, bottomStart = 18.dp)
    } else {
        RoundedCornerShape(topStart = if (first) 18.dp else 6.dp, topEnd = 18.dp, bottomEnd = 18.dp, bottomStart = 6.dp)
    }
    Box(
        modifier
            .clip(shape)
            .background(if (mine) w.primary else w.bubble)
            .padding(horizontal = 13.dp, vertical = 9.dp),
    ) { content() }
}

@OptIn(ExperimentalFoundationApi::class)
@Composable
private fun MessageGroup(
    model: MessengerModel,
    messages: List<DeskusMessage>,
    showStatus: Boolean,
    onReply: (DeskusQuote, String?) -> Unit,
    onOpen: (DeskusAttachment) -> Unit,
) {
    val w = LocalW.current
    val first = messages.first()
    val last = messages.last()
    val mine = first.mine
    val author = first.author
    val ai = !mine && first.ai
    val failed = if (mine) messages.firstOrNull { it.status == DeskusMessage.Status.FAILED } else null
    val maxWidth = (LocalConfiguration.current.screenWidthDp * 0.78f).dp
    val who = if (mine) "Вы" else author?.short ?: model.brandName
    Column(Modifier.fillMaxWidth().padding(top = 6.dp)) {
        messages.forEachIndexed { index, m ->
            val isLast = index == messages.size - 1
            Row(
                Modifier.fillMaxWidth().padding(top = if (index == 0) 0.dp else 3.dp),
                horizontalArrangement = if (mine) Arrangement.End else Arrangement.Start,
                verticalAlignment = Alignment.Bottom,
            ) {
                if (!mine) {
                    Box(Modifier.size(28.dp)) {
                        if (isLast) {
                            if (ai) AiAvatar(author?.avatar) else PersonAvatar(author, 28.dp, fallbackName = model.brandName, fallbackAvatar = model.logoUrl)
                        }
                    }
                    Spacer(Modifier.width(8.dp))
                }
                Column(Modifier.widthIn(max = maxWidth), horizontalAlignment = if (mine) Alignment.End else Alignment.Start, verticalArrangement = Arrangement.spacedBy(4.dp)) {
                    if (m.text.isNotEmpty() || m.quote != null) {
                        val quoteText = m.text.ifEmpty { m.attachments.firstOrNull()?.name.orEmpty() }
                        Bubble(
                            mine, index == 0,
                            Modifier
                                .combinedClickable(
                                    onClick = {},
                                    onLongClick = { onReply(DeskusQuote(who, quoteText.take(300)), m.id) },
                                    onLongClickLabel = "Ответить",
                                )
                                .semantics(mergeDescendants = true) {
                                    contentDescription = (if (mine) "Вы" else (author?.name ?: model.brandName) + if (ai) ", ИИ" else "") +
                                        ": " + (m.quote?.let { "в ответ на «${it.text}». " } ?: "") + m.text + ", " + DeskusTime.clock(m.at)
                                },
                        ) {
                            Column {
                                m.quote?.let { q ->
                                    Row(Modifier.padding(bottom = 6.dp)) {
                                        Box(Modifier.width(3.dp).height(34.dp).clip(RoundedCornerShape(2.dp)).background(if (mine) w.onPrimary.copy(alpha = 0.6f) else w.ink))
                                        Spacer(Modifier.width(8.dp))
                                        Column {
                                            if (q.author.isNotEmpty()) Text(q.author, color = if (mine) w.onPrimary else w.text, fontSize = 12.5.sp, fontWeight = FontWeight.SemiBold, maxLines = 1)
                                            Text(q.text, color = (if (mine) w.onPrimary else w.text).copy(alpha = 0.8f), fontSize = 12.5.sp, maxLines = 2, overflow = TextOverflow.Ellipsis)
                                        }
                                    }
                                }
                                val color = if (mine) w.onPrimary else w.text
                                val link = if (mine) w.onPrimary else w.ink
                                if (ai) {
                                    AiText(m.text, color, link, TextStyle(fontSize = 15.sp, lineHeight = 21.sp))
                                } else if (m.text.isNotEmpty()) {
                                    Text(linkified(m.text, link), color = color, fontSize = 15.sp, lineHeight = 21.sp)
                                }
                            }
                        }
                    }
                    for (a in m.attachments) AttachmentView(a, mine, onOpen)
                    if (mine && m.reaction != null) {
                        Box(
                            Modifier
                                .clip(RoundedCornerShape(999.dp))
                                .background(w.bg)
                                .border(1.dp, w.border, RoundedCornerShape(999.dp))
                                .padding(horizontal = 7.dp, vertical = 2.dp)
                                .semantics { contentDescription = "Реакция поддержки: ${m.reaction}" },
                        ) { Text(m.reaction, fontSize = 14.sp) }
                    }
                }
            }
        }
        // Подпись группы: время и «Прочитано» у своих, имя у ответов поддержки.
        val metaPadding = if (mine) Modifier.fillMaxWidth().padding(top = 4.dp) else Modifier.fillMaxWidth().padding(start = 36.dp, top = 4.dp)
        if (failed != null) {
            Row(metaPadding, horizontalArrangement = Arrangement.End, verticalAlignment = Alignment.CenterVertically) {
                Text("Не отправлено · ", color = w.danger, fontSize = 12.sp)
                Text(
                    "Повторить", color = w.danger, fontSize = 12.sp, fontWeight = FontWeight.SemiBold,
                    modifier = Modifier.clip(RoundedCornerShape(6.dp)).clickable(role = Role.Button) { model.retry(failed.id) }.padding(horizontal = 4.dp, vertical = 6.dp),
                )
            }
        } else if (mine) {
            Row(metaPadding, horizontalArrangement = Arrangement.End, verticalAlignment = Alignment.CenterVertically) {
                Text(DeskusTime.clock(last.at), color = w.subtle, fontSize = 11.5.sp)
                when {
                    last.status == DeskusMessage.Status.SENDING -> Text(" · Отправляем…", color = w.subtle, fontSize = 11.5.sp)
                    showStatus && last.read -> {
                        Text(" · ", color = w.subtle, fontSize = 11.5.sp)
                        WIcon(WIcons.checks, null, tint = w.ink, size = 14.dp)
                        Text(" Прочитано", color = w.subtle, fontSize = 11.5.sp)
                    }
                    showStatus -> {
                        Text(" · ", color = w.subtle, fontSize = 11.5.sp)
                        WIcon(WIcons.check, null, tint = w.subtle, size = 13.dp)
                        Text(" Отправлено", color = w.subtle, fontSize = 11.5.sp)
                    }
                }
            }
        } else {
            Row(metaPadding, verticalAlignment = Alignment.CenterVertically) {
                Text(if (ai) author?.name ?: author?.short ?: model.brandName else author?.short ?: model.brandName, color = w.subtle, fontSize = 11.5.sp)
                if (ai) {
                    Spacer(Modifier.width(5.dp))
                    AiMark()
                }
                Text(" · " + DeskusTime.clock(last.at), color = w.subtle, fontSize = 11.5.sp)
            }
        }
    }
}

/** Метка «ИИ» у ответов помощника Нейтрона. */
@Composable
private fun AiMark() {
    val w = LocalW.current
    Text(
        "ИИ", color = w.muted, fontSize = 10.5.sp, fontWeight = FontWeight.SemiBold,
        modifier = Modifier
            .border(1.dp, w.borderStrong, RoundedCornerShape(5.dp))
            .padding(horizontal = 5.dp)
            .semantics { contentDescription = "Ответ ИИ-помощника" },
    )
}

/** Значок помощника: его аватар или искры ИИ. */
@Composable
private fun AiAvatar(src: String?, size: androidx.compose.ui.unit.Dp = 28.dp) {
    val w = LocalW.current
    val image = rememberRemoteImage(src, 128)
    Box(Modifier.size(size).clip(CircleShape).background(w.primarySoft), contentAlignment = Alignment.Center) {
        if (image != null) Image(image, null, Modifier.size(size), contentScale = ContentScale.Crop)
        else WIcon(WIcons.sparkles, null, tint = w.ink, size = size * 0.55f)
    }
}

@Composable
private fun AttachmentView(a: DeskusAttachment, mine: Boolean, onOpen: (DeskusAttachment) -> Unit) {
    val w = LocalW.current
    if (a.kind != DeskusAttachment.Kind.FILE) {
        val image = rememberRemoteImage(a.url, 1080)
        val shape = RoundedCornerShape(14.dp)
        Box(
            Modifier
                .widthIn(max = 240.dp)
                .clip(shape)
                .background(w.bubble)
                .border(1.dp, w.border, shape)
                .clickable(role = Role.Image, onClickLabel = "Открыть на весь экран") { onOpen(a) }
                .semantics { contentDescription = "Изображение ${a.name}" },
        ) {
            if (image != null) {
                val ratio = (image.width.toFloat() / image.height.coerceAtLeast(1)).coerceIn(0.5f, 2.2f)
                Image(image, null, Modifier.width(240.dp).height((240f / ratio).dp), contentScale = ContentScale.Crop)
            } else {
                Box(Modifier.size(240.dp, 160.dp), contentAlignment = Alignment.Center) { WIcon(WIcons.photo, null, tint = w.subtle, size = 28.dp) }
            }
        }
        return
    }
    Bubble(mine, true, Modifier.clickable(role = Role.Button, onClickLabel = "Открыть файл") { onOpen(a) }.semantics(mergeDescendants = true) { contentDescription = "Файл ${a.name}" + (a.size?.let { ", $it" } ?: "") }) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Box(Modifier.size(36.dp).clip(RoundedCornerShape(10.dp)).background((if (mine) w.onPrimary else w.ink).copy(alpha = 0.14f)), contentAlignment = Alignment.Center) {
                WIcon(WIcons.file, null, tint = if (mine) w.onPrimary else w.ink, size = 19.dp)
            }
            Spacer(Modifier.width(10.dp))
            Column {
                Text(a.name, color = if (mine) w.onPrimary else w.text, fontSize = 13.5.sp, fontWeight = FontWeight.SemiBold, maxLines = 1, overflow = TextOverflow.Ellipsis)
                a.size?.let { Text(it, color = (if (mine) w.onPrimary else w.text).copy(alpha = 0.75f), fontSize = 12.sp) }
            }
        }
    }
}

/* ─────────── «печатает» ─────────── */

@Composable
private fun TypingRow(model: MessengerModel) {
    val w = LocalW.current
    val ai = model.chat.typingAuthor?.takeIf { it.ai }
    val name = ai?.name ?: model.chat.operator?.short
    val label = if (name != null) "$name печатает…" else "Оператор печатает…"
    Column(Modifier.padding(top = 8.dp).semantics(mergeDescendants = true) { contentDescription = label; liveRegion = LiveRegionMode.Polite }) {
        Row(verticalAlignment = Alignment.Bottom) {
            if (ai != null) AiAvatar(ai.avatar) else PersonAvatar(model.chat.operator, 28.dp, fallbackName = model.brandName, fallbackAvatar = model.logoUrl)
            Spacer(Modifier.width(8.dp))
            Bubble(false, true) {
                val transition = rememberInfiniteTransition(label = "typing")
                Row(horizontalArrangement = Arrangement.spacedBy(4.dp), modifier = Modifier.padding(vertical = 4.dp)) {
                    for (i in 0 until 3) {
                        val alpha by transition.animateFloat(
                            initialValue = 0.25f,
                            targetValue = 1f,
                            animationSpec = infiniteRepeatable(tween(600, delayMillis = i * 150, easing = LinearEasing), RepeatMode.Reverse),
                            label = "dot$i",
                        )
                        Box(Modifier.size(7.dp).alpha(alpha).clip(CircleShape).background(w.muted))
                    }
                }
            }
        }
        Row(Modifier.padding(start = 36.dp, top = 4.dp), verticalAlignment = Alignment.CenterVertically) {
            Text(name ?: "Оператор", color = w.subtle, fontSize = 11.5.sp)
            if (ai != null) {
                Spacer(Modifier.width(5.dp))
                AiMark()
            }
            Text(" · печатает…", color = w.subtle, fontSize = 11.5.sp)
        }
    }
}

/* ─────────── формы ─────────── */

private fun digits(value: String) = value.count { it.isDigit() }

private fun fieldError(field: DeskusFormField, value: Any?): String? {
    val text = (value as? String)?.trim().orEmpty()
    when (field.type) {
        "number" -> if (text.isNotEmpty() && text.replace(',', '.').replace(" ", "").toDoubleOrNull() == null) return "Здесь нужно число"
        "date" -> if (text.isNotEmpty() && !Regex("^\\d{2}\\.\\d{2}\\.\\d{4}$|^\\d{4}-\\d{2}-\\d{2}$").matches(text)) return "Укажите дату в формате ДД.ММ.ГГГГ"
        "list" -> if (text.isNotEmpty() && text !in field.options) return "Выберите один из вариантов списка"
    }
    if (!field.required) return null
    return when (field.type) {
        "checkbox" -> if (value != true) "Отметьте, чтобы продолжить" else null
        "list" -> if (text.isEmpty()) "Выберите вариант" else null
        else -> if (text.isEmpty()) "Заполните поле" else null
    }
}

private fun filled(fields: List<DeskusFormField>, values: Map<String, Any>): Map<String, Any> {
    val out = LinkedHashMap<String, Any>()
    for (f in fields) {
        val v = values[f.id] ?: continue
        if (v == "" || v == false) continue
        out[f.id] = if (v is String) v.trim() else v
    }
    return out
}

@Composable
private fun CustomFields(fields: List<DeskusFormField>, values: MutableMap<String, Any>, tried: Boolean) {
    val w = LocalW.current
    for (field in fields) {
        val value = values[field.id]
        val error = if (tried) fieldError(field, value) else null
        when (field.type) {
            "checkbox" -> {
                WCheck(value == true, { values[field.id] = it }, error != null) {
                    Text(field.name + if (field.required) " *" else "", color = w.text, fontSize = 14.sp, modifier = Modifier.weight(1f))
                }
                if (error != null) Text(error, color = w.danger, fontSize = 12.sp, modifier = Modifier.padding(start = 12.dp))
            }
            "list" -> {
                var open by remember { mutableStateOf(false) }
                Box {
                    Row(
                        Modifier
                            .fillMaxWidth()
                            .clip(RoundedCornerShape(12.dp))
                            .border(1.dp, if (error != null) w.danger else w.borderStrong, RoundedCornerShape(12.dp))
                            .clickable(role = Role.DropdownList, onClickLabel = "Выбрать вариант") { open = true }
                            .heightIn(min = 52.dp)
                            .padding(horizontal = 14.dp),
                        verticalAlignment = Alignment.CenterVertically,
                    ) {
                        Text(
                            (value as? String)?.takeIf { it.isNotEmpty() } ?: (field.name + if (field.required) " *" else ""),
                            color = if ((value as? String).isNullOrEmpty()) w.muted else w.text,
                            fontSize = 15.sp, modifier = Modifier.weight(1f),
                        )
                        WIcon(WIcons.chevronRight, null, tint = w.subtle, size = 16.dp)
                    }
                    DropdownMenu(open, { open = false }) {
                        for (option in field.options) {
                            DropdownMenuItem(text = { Text(option) }, onClick = {
                                values[field.id] = option
                                open = false
                            })
                        }
                    }
                }
                if (error != null) Text(error, color = w.danger, fontSize = 12.sp, modifier = Modifier.padding(start = 12.dp))
            }
            else -> WField(
                field.name + if (field.required) " *" else "",
                (value as? String).orEmpty(),
                { values[field.id] = it },
                error,
                keyboard = when (field.type) {
                    "number" -> KeyboardType.Decimal
                    "date" -> KeyboardType.Number
                    else -> KeyboardType.Text
                },
            )
        }
    }
}

/** Форма «Как к вам обратиться?» — до чата (before) или после первого сообщения (after). */
@Composable
private fun PrechatForm(model: MessengerModel, done: Boolean, onOpenDoc: (String) -> Unit) {
    val c = model.config ?: return
    val w = LocalW.current
    val dialog = c.widget.dialog
    if (done) {
        val who = model.lead?.name?.takeIf { it.isNotBlank() }?.let { "Спасибо, $it! " } ?: "Спасибо! "
        DoneNote(
            who + when {
                dialog.askContacts == "before" -> "Теперь напишите ваш вопрос."
                dialog.askEmail -> "Контакты сохранены — если закроете чат, ответ придёт на почту."
                else -> "Контакты сохранены — если закроете чат, мы перезвоним."
            },
        )
        return
    }
    var name by remember { mutableStateOf(model.lead?.name.orEmpty()) }
    var email by remember { mutableStateOf(model.lead?.email.orEmpty()) }
    var phone by remember { mutableStateOf(model.lead?.phone.orEmpty()) }
    val extra = remember { mutableStateMapOf<String, Any>().apply { model.lead?.fields?.let { putAll(it) } } }
    var policyAt by remember { mutableStateOf<Long?>(null) }
    var personalAt by remember { mutableStateOf<Long?>(null) }
    var tried by remember { mutableStateOf(false) }
    val needConsent = dialog.consent
    val errName = if (dialog.askName && name.isBlank()) "Как к вам обращаться?" else null
    val errEmail = if (dialog.askEmail && !DeskusFormat.EMAIL.matches(email.trim())) (if (email.isNotBlank()) "Проверьте адрес почты" else "Укажите почту для ответа") else null
    val errPhone = if (dialog.askPhone && digits(phone) < 10) "Укажите телефон — 10 цифр после +7" else null
    val errConsent = needConsent && (policyAt == null || personalAt == null)
    val errFields = c.runtime.formFields.any { fieldError(it, extra[it.id]) != null }
    val valid = errName == null && errEmail == null && errPhone == null && !errConsent && !errFields
    InlineCard {
        Text(dialog.formTitle.ifBlank { "Как к вам обратиться?" }, color = w.text, fontSize = 16.sp, fontWeight = FontWeight.SemiBold)
        if (dialog.formText.isNotBlank()) Text(dialog.formText, color = w.muted, fontSize = 13.5.sp, modifier = Modifier.padding(top = 4.dp))
        Column(Modifier.padding(top = 10.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
            if (dialog.askName) WField("Имя", name, { name = it }, if (tried) errName else null)
            if (dialog.askEmail) WField("Email", email, { email = it }, if (tried) errEmail else null, KeyboardType.Email)
            if (dialog.askPhone) WField("Телефон", phone, { phone = it }, if (tried) errPhone else null, KeyboardType.Phone)
            CustomFields(c.runtime.formFields, extra, tried)
            if (needConsent) {
                ConsentChecks(dialog.policyLabel, dialog.consentLabel, policyAt, personalAt, { policyAt = it }, { personalAt = it }, tried && errConsent, onOpenDoc)
            }
            PrimaryButton("Продолжить", {
                tried = true
                if (!valid) return@PrimaryButton
                model.submitPrechat(
                    Lead(name.trim(), email.trim(), phone.trim(), filled(c.runtime.formFields, extra)),
                    if (needConsent) (policyAt ?: 0L) to (personalAt ?: 0L) else null,
                )
            }, Modifier.fillMaxWidth().padding(top = 6.dp))
            if (!tried) {
                Text(
                    if (needConsent) "Заполните поля и отметьте согласие, чтобы начать чат" else "Заполните поля, чтобы начать чат",
                    color = w.subtle, fontSize = 12.sp, textAlign = TextAlign.Center, modifier = Modifier.fillMaxWidth(),
                )
            }
        }
    }
}

/** Контакты не спрашиваем, а согласие нужно: сообщение само может содержать персональные данные. */
@Composable
private fun ConsentOnly(model: MessengerModel, onAccepted: () -> Unit, onOpenDoc: (String) -> Unit) {
    val c = model.config ?: return
    val w = LocalW.current
    var policyAt by remember { mutableStateOf<Long?>(null) }
    var personalAt by remember { mutableStateOf<Long?>(null) }
    fun check(p: Long?, d: Long?) {
        if (p != null && d != null) {
            onAccepted()
            model.submitPrechat(model.lead ?: Lead("", "", ""), p to d)
        }
    }
    InlineCard {
        Text("Перед первым сообщением подтвердите согласие на обработку данных.", color = w.text, fontSize = 14.sp)
        Spacer(Modifier.height(8.dp))
        ConsentChecks(
            c.widget.dialog.policyLabel, c.widget.dialog.consentLabel, policyAt, personalAt,
            { policyAt = it; check(it, personalAt) }, { personalAt = it; check(policyAt, it) },
            false, onOpenDoc,
        )
    }
}

/** Заявка вместо чата (режим «форма» или нерабочее время). */
@Composable
private fun RequestForm(model: MessengerModel, onOpenDoc: (String) -> Unit) {
    val c = model.config ?: return
    val w = LocalW.current
    val dialog = c.widget.dialog
    val chat = model.chat
    if (chat.formSent) {
        val to = model.lead?.email?.takeIf { it.isNotBlank() } ?: model.lead?.phone?.takeIf { it.isNotBlank() } ?: "указанные контакты"
        val whenText = if (model.offline) model.schedule.answerAt ?: "в рабочее время" else model.promise.removePrefix("Обычно отвечаем ").removePrefix("Ответим ")
        DoneNote("Заявка принята. Ответим $whenText — на $to.")
        return
    }
    val signedIn = Deskus.isSignedIn || c.runtime.viewer != null
    val askEmail = !signedIn && (dialog.askEmail || !dialog.askPhone)
    val askName = !signedIn && dialog.askName
    val askPhone = !signedIn && dialog.askPhone
    var name by remember { mutableStateOf(model.lead?.name.orEmpty()) }
    var email by remember { mutableStateOf(model.lead?.email.orEmpty()) }
    var phone by remember { mutableStateOf(model.lead?.phone.orEmpty()) }
    var message by remember { mutableStateOf("") }
    val extra = remember { mutableStateMapOf<String, Any>() }
    var policyAt by remember { mutableStateOf<Long?>(null) }
    var personalAt by remember { mutableStateOf<Long?>(null) }
    var tried by remember { mutableStateOf(false) }
    val needConsent = dialog.consent && !signedIn
    val errName = if (askName && name.isBlank()) "Как к вам обращаться?" else null
    val errEmail = if (askEmail && !DeskusFormat.EMAIL.matches(email.trim())) (if (email.isNotBlank()) "Проверьте адрес почты" else "Укажите почту для ответа") else null
    val errPhone = if (askPhone && digits(phone) < 10) "Укажите телефон — 10 цифр после +7" else null
    val errMessage = if (message.isBlank()) "Опишите вопрос" else null
    val errConsent = needConsent && (policyAt == null || personalAt == null)
    val fields = if (signedIn) emptyList() else c.runtime.formFields
    val valid = errName == null && errEmail == null && errPhone == null && errMessage == null && !errConsent && fields.none { fieldError(it, extra[it.id]) != null }
    InlineCard {
        Text(if (model.offline) "Оставьте заявку" else "Оставить заявку", color = w.text, fontSize = 16.sp, fontWeight = FontWeight.SemiBold)
        Text(
            if (model.offline) dialog.offlineText.ifBlank { "Опишите вопрос — ответим в рабочее время." } else "Опишите вопрос — ответим на почту или перезвоним в рабочее время.",
            color = w.muted, fontSize = 13.5.sp, modifier = Modifier.padding(top = 4.dp),
        )
        Column(Modifier.padding(top = 10.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
            if (askName) WField("Имя", name, { name = it }, if (tried) errName else null)
            if (askEmail) WField("Email", email, { email = it }, if (tried) errEmail else null, KeyboardType.Email)
            if (askPhone) WField("Телефон", phone, { phone = it }, if (tried) errPhone else null, KeyboardType.Phone)
            CustomFields(fields, extra, tried)
            WField("Ваш вопрос", message, { message = it }, if (tried) errMessage else null, singleLine = false, minLines = 3, maxLength = 2000)
            if (needConsent) ConsentChecks(dialog.policyLabel, dialog.consentLabel, policyAt, personalAt, { policyAt = it }, { personalAt = it }, tried && errConsent, onOpenDoc)
            PrimaryButton("Отправить заявку", {
                tried = true
                if (!valid) return@PrimaryButton
                model.submitForm(
                    Lead(name.trim(), email.trim(), phone.trim(), filled(fields, extra)),
                    message.trim(),
                    if (needConsent) (policyAt ?: 0L) to (personalAt ?: 0L) else null,
                )
            }, Modifier.fillMaxWidth().padding(top = 4.dp))
        }
    }
}

/* ─────────── оценка ─────────── */

@Composable
private fun RatingCard(model: MessengerModel) {
    val c = model.config ?: return
    val w = LocalW.current
    val dialog = c.widget.dialog
    val r = model.chat.rating
    val stars = dialog.ratingScale == "stars"
    val askCsat = dialog.csat
    val askCes = dialog.ces
    val ready = if (askCsat) r.score != null else r.effort != null

    @Composable
    fun scale(readonly: Boolean) {
        Row(Modifier.fillMaxWidth().padding(top = 12.dp), horizontalArrangement = Arrangement.SpaceEvenly) {
            for ((pair, label) in EMOJI_SCALE) {
                val (value, emoji) = pair
                val picked = r.score == value
                val lit = stars && (r.score ?: 0) >= value
                Box(
                    Modifier
                        .size(48.dp)
                        .clip(CircleShape)
                        .background(if (picked && !stars) w.primarySoft else Color.Transparent)
                        .clickable(enabled = !readonly, role = Role.RadioButton) { model.setRating(score = value) }
                        .semantics { contentDescription = "$value из 5 — $label" + if (picked) ", выбрано" else "" }
                        .alpha(if (!stars && r.score != null && !picked) 0.45f else 1f),
                    contentAlignment = Alignment.Center,
                ) {
                    if (stars) WIcon(WIcons.star, null, tint = if (lit) w.star else w.border, size = 30.dp)
                    else Text(emoji, fontSize = 28.sp)
                }
            }
        }
    }

    @Composable
    fun effortScale(readonly: Boolean) {
        Row(Modifier.fillMaxWidth().padding(top = 10.dp), horizontalArrangement = Arrangement.spacedBy(6.dp)) {
            for (n in 1..7) {
                val picked = r.effort == n
                Box(
                    Modifier
                        .weight(1f)
                        .heightIn(min = 40.dp)
                        .clip(RoundedCornerShape(10.dp))
                        .background(if (picked) w.primary else w.canvas)
                        .border(1.dp, if (picked) w.primary else w.border, RoundedCornerShape(10.dp))
                        .clickable(enabled = !readonly, role = Role.RadioButton) { model.setRating(effort = n) }
                        .semantics { contentDescription = "$n из 7" + if (picked) ", выбрано" else "" },
                    contentAlignment = Alignment.Center,
                ) { Text(n.toString(), color = if (picked) w.onPrimary else w.text, fontSize = 15.sp, fontWeight = FontWeight.SemiBold) }
            }
        }
        if (!readonly) {
            Row(Modifier.fillMaxWidth().padding(top = 4.dp)) {
                Text("Очень трудно", color = w.subtle, fontSize = 11.5.sp, modifier = Modifier.weight(1f))
                Text("Очень легко", color = w.subtle, fontSize = 11.5.sp)
            }
        }
    }

    InlineCard {
        if (r.sent) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                WIcon(WIcons.circleCheck, null, tint = w.success, size = 22.dp)
                Spacer(Modifier.width(10.dp))
                Text(dialog.ratingThanks.ifBlank { "Спасибо за оценку!" }, color = w.text, fontSize = 14.5.sp, fontWeight = FontWeight.SemiBold)
            }
            if (r.score != null) {
                if (stars) scale(true) else {
                    val picked = EMOJI_SCALE.firstOrNull { it.first.first == r.score }
                    Row(Modifier.padding(top = 12.dp), verticalAlignment = Alignment.CenterVertically) {
                        Text(picked?.first?.second.orEmpty(), fontSize = 28.sp)
                        Spacer(Modifier.width(10.dp))
                        Text("Ваша оценка: " + picked?.second?.lowercase().orEmpty(), color = w.muted, fontSize = 13.sp)
                    }
                }
            }
            r.effort?.let { Text("Лёгкость решения: $it из 7", color = w.muted, fontSize = 13.sp, modifier = Modifier.padding(top = 10.dp)) }
            if (r.comment.isNotBlank()) Text("«${r.comment}»", color = w.muted, fontSize = 13.sp, fontStyle = FontStyle.Italic, modifier = Modifier.padding(top = 10.dp))
            return@InlineCard
        }
        if (askCsat) {
            Text(dialog.ratingTitle.ifBlank { "Оцените помощь оператора" }, color = w.text, fontSize = 16.sp, fontWeight = FontWeight.SemiBold)
            if (dialog.ratingText.isNotBlank()) Text(dialog.ratingText, color = w.muted, fontSize = 13.5.sp, modifier = Modifier.padding(top = 4.dp))
            scale(false)
            if (!stars) {
                Row(Modifier.fillMaxWidth().padding(top = 2.dp, start = 12.dp, end = 12.dp)) {
                    Text("Ужасно", color = w.subtle, fontSize = 11.5.sp, modifier = Modifier.weight(1f))
                    Text("Отлично", color = w.subtle, fontSize = 11.5.sp)
                }
            }
        }
        if (askCes && (!askCsat || r.score != null)) {
            Text(
                dialog.cesQuestion ?: "Насколько легко было решить ваш вопрос?",
                color = w.text, fontSize = if (askCsat) 14.5.sp else 16.sp, fontWeight = FontWeight.SemiBold,
                modifier = Modifier.padding(top = if (askCsat) 14.dp else 0.dp),
            )
            effortScale(false)
        }
        if (ready) {
            Spacer(Modifier.height(12.dp))
            WField("Что можно улучшить? Необязательно", r.comment, { model.setRating(comment = it) }, singleLine = false, minLines = 2, maxLength = 1000)
            PrimaryButton(if (r.sending) "Отправляем…" else "Отправить оценку", { model.submitRating() }, Modifier.fillMaxWidth().padding(top = 8.dp), busy = r.sending)
        }
    }
}

/* ─────────── поле ввода ─────────── */

@Composable
private fun Composer(model: MessengerModel, replyTo: Pair<DeskusQuote, String?>?, onCancelReply: () -> Unit) {
    val c = model.config ?: return
    val w = LocalW.current
    val scope = rememberCoroutineScope()
    var text by remember(model.chat.sessionId) { mutableStateOf("") }
    val attachments = remember(model.chat.sessionId) { mutableStateListOf<DeskusAttachment>() }
    var uploading by remember { mutableIntStateOf(0) }
    var menu by remember { mutableStateOf(false) }
    val prechat = model.prechatShown
    val locked = (prechat == Prechat.FORM && c.widget.dialog.askContacts == "before") || prechat == Prechat.CONSENT
    val canSend = !locked && uploading == 0 && (text.isNotBlank() || attachments.isNotEmpty())

    fun upload(uris: List<Uri>) {
        for (uri in uris.take(5 - attachments.size)) {
            uploading += 1
            scope.launch {
                try {
                    model.upload(uri)?.let { attachments.add(it) }
                } finally {
                    uploading -= 1
                }
            }
        }
    }
    val photos = rememberLauncherForActivityResult(ActivityResultContracts.PickMultipleVisualMedia(5)) { uris -> upload(uris) }
    val files = rememberLauncherForActivityResult(ActivityResultContracts.OpenMultipleDocuments()) { uris -> upload(uris) }

    fun send() {
        if (!canSend) return
        model.send(text.trim(), attachments.toList(), replyTo?.first, replyTo?.second)
        text = ""
        model.onDraftChange("")
        attachments.clear()
        onCancelReply()
    }

    Column(Modifier.fillMaxWidth().background(w.bg)) {
        Box(Modifier.fillMaxWidth().height(1.dp).background(w.border))
        replyTo?.let { (quote, _) ->
            Row(Modifier.padding(start = 14.dp, end = 4.dp, top = 6.dp), verticalAlignment = Alignment.CenterVertically) {
                WIcon(WIcons.reply, null, tint = w.ink, size = 16.dp)
                Spacer(Modifier.width(8.dp))
                Column(Modifier.weight(1f)) {
                    Text(quote.author, color = w.text, fontSize = 12.5.sp, fontWeight = FontWeight.SemiBold)
                    Text(quote.text, color = w.muted, fontSize = 12.5.sp, maxLines = 1, overflow = TextOverflow.Ellipsis)
                }
                IconBtn(WIcons.close, "Отменить ответ", onCancelReply, tint = w.muted, size = 16.dp)
            }
        }
        for ((index, a) in attachments.withIndex()) {
            Row(Modifier.padding(start = 14.dp, end = 4.dp, top = 6.dp), verticalAlignment = Alignment.CenterVertically) {
                val image = if (a.kind != DeskusAttachment.Kind.FILE) rememberRemoteImage(a.url, 200) else null
                Box(Modifier.size(38.dp).clip(RoundedCornerShape(8.dp)).background(w.canvas), contentAlignment = Alignment.Center) {
                    if (image != null) Image(image, null, Modifier.size(38.dp), contentScale = ContentScale.Crop)
                    else WIcon(WIcons.file, null, tint = w.muted, size = 18.dp)
                }
                Spacer(Modifier.width(10.dp))
                Column(Modifier.weight(1f)) {
                    Text(a.name, color = w.text, fontSize = 13.sp, fontWeight = FontWeight.SemiBold, maxLines = 1, overflow = TextOverflow.Ellipsis)
                    Text((a.size?.let { "$it · " } ?: "") + "отправится вместе с сообщением", color = w.muted, fontSize = 12.sp)
                }
                IconBtn(WIcons.close, "Убрать вложение ${a.name}", { attachments.removeAt(index) }, tint = w.muted, size = 16.dp)
            }
        }
        if (uploading > 0) {
            Text("Загружаем файл…", color = w.muted, fontSize = 13.sp, modifier = Modifier.padding(start = 16.dp, top = 6.dp).semantics { liveRegion = LiveRegionMode.Polite })
        }
        Row(Modifier.padding(horizontal = 6.dp, vertical = 6.dp), verticalAlignment = Alignment.Bottom) {
            Box {
                IconBtn(WIcons.paperclip, "Прикрепить файл — до ${c.runtime.uploadMaxMb} МБ", { menu = true }, tint = w.muted, enabled = !locked && attachments.size < 5)
                DropdownMenu(menu, { menu = false }) {
                    DropdownMenuItem(text = { Text("Фото") }, leadingIcon = { WIcon(WIcons.photo, null, size = 18.dp) }, onClick = {
                        menu = false
                        photos.launch(PickVisualMediaRequest(ActivityResultContracts.PickVisualMedia.ImageOnly))
                    })
                    DropdownMenuItem(text = { Text("Файл") }, leadingIcon = { WIcon(WIcons.file, null, size = 18.dp) }, onClick = {
                        menu = false
                        files.launch(arrayOf("image/*", "application/pdf", "text/*", "application/*"))
                    })
                }
            }
            Box(
                Modifier
                    .weight(1f)
                    .heightIn(min = 44.dp)
                    .clip(RoundedCornerShape(22.dp))
                    .background(w.canvas)
                    .border(1.dp, w.border, RoundedCornerShape(22.dp))
                    .padding(horizontal = 14.dp, vertical = 11.dp),
                contentAlignment = Alignment.CenterStart,
            ) {
                if (text.isEmpty()) {
                    Text(
                        if (locked) (if (prechat == Prechat.CONSENT) "Сначала отметьте согласие выше" else "Сначала заполните поля выше") else "Напишите сообщение…",
                        color = w.subtle, fontSize = 15.sp, maxLines = 1, overflow = TextOverflow.Ellipsis,
                    )
                }
                BasicTextField(
                    value = text,
                    onValueChange = {
                        text = it.take(MESSAGE_LIMIT)
                        model.onDraftChange(text)
                    },
                    enabled = !locked,
                    maxLines = 5,
                    textStyle = TextStyle(color = w.text, fontSize = 15.sp, lineHeight = 20.sp),
                    cursorBrush = SolidColor(w.ink),
                    keyboardOptions = KeyboardOptions(capitalization = KeyboardCapitalization.Sentences),
                    modifier = Modifier.fillMaxWidth().semantics { contentDescription = "Сообщение" },
                )
            }
            Spacer(Modifier.width(6.dp))
            Box(
                Modifier
                    .size(44.dp)
                    .clip(CircleShape)
                    .background(if (canSend) w.primary else w.bubble)
                    .clickable(enabled = canSend, role = Role.Button, onClick = ::send)
                    .semantics { contentDescription = "Отправить" },
                contentAlignment = Alignment.Center,
            ) { WIcon(WIcons.send, null, tint = if (canSend) w.onPrimary else w.subtle, size = 19.dp) }
        }
        if (text.length > MESSAGE_LIMIT - 200) {
            Text("${text.length}/$MESSAGE_LIMIT", color = w.subtle, fontSize = 11.sp, modifier = Modifier.align(Alignment.End).padding(end = 16.dp, bottom = 4.dp))
        }
    }
}

/* ─────────── картинка на весь экран и документы ─────────── */

@Composable
private fun ImageViewer(a: DeskusAttachment, onClose: () -> Unit, onOpen: (String) -> Unit) {
    val image = rememberRemoteImage(a.url, 2048)
    var scale by remember { mutableStateOf(1f) }
    var offset by remember { mutableStateOf(Offset.Zero) }
    Dialog(onDismissRequest = onClose, properties = DialogProperties(usePlatformDefaultWidth = false)) {
        Box(Modifier.fillMaxSize().background(Color.Black)) {
            if (image != null) {
                Image(
                    image, a.name,
                    Modifier
                        .fillMaxSize()
                        .pointerInput(Unit) {
                            detectTransformGestures { _, pan, zoom, _ ->
                                scale = (scale * zoom).coerceIn(1f, 5f)
                                offset = if (scale == 1f) Offset.Zero else offset + pan
                            }
                        }
                        .graphicsLayer(scaleX = scale, scaleY = scale, translationX = offset.x, translationY = offset.y),
                    contentScale = ContentScale.Fit,
                )
            } else {
                Text("Загружаем…", color = Color.White, modifier = Modifier.align(Alignment.Center))
            }
            Row(Modifier.fillMaxWidth().padding(8.dp), verticalAlignment = Alignment.CenterVertically) {
                Text(a.name, color = Color.White, fontSize = 14.sp, maxLines = 1, overflow = TextOverflow.Ellipsis, modifier = Modifier.weight(1f).padding(start = 8.dp))
                a.url?.let { url -> IconBtn(WIcons.external, "Открыть в другом приложении", { onOpen(Deskus.client?.absolute(url) ?: url) }, tint = Color.White) }
                IconBtn(WIcons.close, "Закрыть", onClose, tint = Color.White)
            }
        }
    }
}

@OptIn(androidx.compose.material3.ExperimentalMaterial3Api::class)
@Composable
private fun DocSheet(model: MessengerModel, which: String, onClose: () -> Unit) {
    val c = model.config ?: return
    val w = LocalW.current
    androidx.compose.material3.ModalBottomSheet(onDismissRequest = onClose, containerColor = w.bg) {
        Column(Modifier.fillMaxWidth().padding(horizontal = 20.dp).padding(bottom = 24.dp)) {
            Text(
                if (which == "policy") "Политика обработки персональных данных" else "Согласие на обработку персональных данных",
                color = w.text, fontSize = 17.sp, fontWeight = FontWeight.SemiBold,
            )
            Spacer(Modifier.height(12.dp))
            Box(Modifier.heightIn(max = (LocalConfiguration.current.screenHeightDp * 0.7f).dp)) {
                LazyColumn {
                    item {
                        Text(
                            (if (which == "policy") c.widget.dialog.policyText else c.widget.dialog.consentText).ifBlank { "Текст документа не заполнен." },
                            color = w.text, fontSize = 14.sp, lineHeight = 21.sp,
                        )
                    }
                }
            }
        }
    }
}
