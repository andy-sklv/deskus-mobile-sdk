package ru.deskus.messenger.ui

import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.RowScope
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material3.Checkbox
import androidx.compose.material3.CheckboxDefaults
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.OutlinedTextFieldDefaults
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.text.LinkAnnotation
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.TextLinkStyles
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.style.TextDecoration
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.text.withLink
import androidx.compose.ui.text.withStyle
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import ru.deskus.messenger.DeskusFormat
import ru.deskus.messenger.DeskusPerson

/* ─────────── значки и кнопки ─────────── */

@Composable
internal fun WIcon(icon: ImageVector, contentDescription: String?, modifier: Modifier = Modifier, tint: Color = LocalW.current.text, size: Dp = 20.dp) {
    Icon(icon, contentDescription, modifier.size(size), tint = tint)
}

/** Круглая кнопка-значок 44 dp (под палец), подпись — для TalkBack. */
@Composable
internal fun IconBtn(icon: ImageVector, label: String, onClick: () -> Unit, tint: Color = LocalW.current.text, enabled: Boolean = true, size: Dp = 22.dp) {
    Box(
        modifier = Modifier
            .size(44.dp)
            .clip(CircleShape)
            .clickable(enabled = enabled, role = Role.Button, onClickLabel = label, onClick = onClick)
            .semantics { contentDescription = label },
        contentAlignment = Alignment.Center,
    ) {
        Icon(icon, null, Modifier.size(size), tint = if (enabled) tint else tint.copy(alpha = 0.4f))
    }
}

@Composable
internal fun PrimaryButton(text: String, onClick: () -> Unit, modifier: Modifier = Modifier, enabled: Boolean = true, icon: ImageVector? = null, busy: Boolean = false) {
    val w = LocalW.current
    Row(
        modifier = modifier
            .heightIn(min = 48.dp)
            .clip(RoundedCornerShape(12.dp))
            .background(if (enabled) w.primary else w.primary.copy(alpha = 0.45f))
            .clickable(enabled = enabled && !busy, role = Role.Button, onClick = onClick)
            .padding(horizontal = 18.dp, vertical = 12.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.Center,
    ) {
        if (busy) {
            CircularProgressIndicator(Modifier.size(18.dp), color = w.onPrimary, strokeWidth = 2.dp)
            Spacer(Modifier.width(10.dp))
        } else if (icon != null) {
            Icon(icon, null, Modifier.size(18.dp), tint = w.onPrimary)
            Spacer(Modifier.width(8.dp))
        }
        Text(text, color = w.onPrimary, fontSize = 15.sp, fontWeight = FontWeight.SemiBold)
    }
}

/* ─────────── аватары и логотип ─────────── */

private val AVATAR_TONES = listOf(
    0xFFE3EAFE to 0xFF2C4ACB,
    0xFFDDF4EC to 0xFF0B7A55,
    0xFFFDEBDD to 0xFFB4520C,
    0xFFEDE7FE to 0xFF6A3FD1,
    0xFFFCE4EC to 0xFFB92A62,
    0xFFDFF3F8 to 0xFF0B6F86,
    0xFFFFF1CC to 0xFF8A5A00,
    0xFFE8F0DA to 0xFF4F7A12,
)

/** Цвета аватара от имени — как avatarTone виджета. */
internal fun avatarTone(name: String): Pair<Color, Color> {
    var h = 0L
    for (ch in name) h = (h * 31 + ch.code) and 0xFFFFFFFFL
    val (bg, fg) = AVATAR_TONES[(h % AVATAR_TONES.size).toInt()]
    return Color(bg) to Color(fg)
}

@Composable
internal fun Avatar(name: String, avatar: String?, size: Dp = 32.dp, presence: Boolean = false) {
    val (bg, fg) = avatarTone(name.ifEmpty { "?" })
    val px = with(LocalDensity.current) { size.roundToPx() * 2 }
    val image = rememberRemoteImage(avatar, maxPx = px.coerceAtMost(256))
    Box(Modifier.size(size).clearAndSetSemantics { }) {
        Box(
            Modifier.size(size).clip(CircleShape).background(bg),
            contentAlignment = Alignment.Center,
        ) {
            if (image != null) {
                Image(image, null, Modifier.size(size).clip(CircleShape), contentScale = ContentScale.Crop)
            } else {
                Text(DeskusFormat.initials(name.ifEmpty { "?" }), color = fg, fontSize = (size.value * 0.38f).coerceAtLeast(10f).sp, fontWeight = FontWeight.SemiBold, maxLines = 1)
            }
        }
        if (presence) {
            Box(
                Modifier
                    .size((size.value * 0.3f).coerceAtLeast(8f).dp)
                    .align(Alignment.BottomEnd)
                    .offset(x = 1.dp, y = 1.dp)
                    .clip(CircleShape)
                    .background(LocalW.current.bg)
                    .padding(1.5.dp)
                    .clip(CircleShape)
                    .background(LocalW.current.success),
            )
        }
    }
}

@Composable
internal fun PersonAvatar(person: DeskusPerson?, size: Dp = 32.dp, presence: Boolean = false, fallbackName: String = "Оператор", fallbackAvatar: String? = null) {
    Avatar(person?.name ?: fallbackName, person?.avatar ?: if (person == null) fallbackAvatar else null, size, presence)
}

@Composable
internal fun TeamStack(people: List<DeskusPerson>, size: Dp = 28.dp, max: Int = 3, ring: Color = LocalW.current.bg) {
    if (people.isEmpty()) return
    Row(Modifier.clearAndSetSemantics { }) {
        people.take(max).forEachIndexed { index, person ->
            Box(
                Modifier
                    .offset(x = (-8 * index).dp)
                    .size(size + 4.dp)
                    .clip(CircleShape)
                    .background(ring),
                contentAlignment = Alignment.Center,
            ) { PersonAvatar(person, size) }
        }
    }
}

/** Логотип: на цветной шапке — белая плитка, на фоне — плитка основного цвета. */
@Composable
internal fun LogoMark(brandName: String, logoText: String?, logoUrl: String?, size: Dp = 36.dp, onColor: Boolean = false) {
    val w = LocalW.current
    val radius = RoundedCornerShape((size.value * 0.28f).dp)
    val px = with(LocalDensity.current) { size.roundToPx() * 2 }
    val image = rememberRemoteImage(logoUrl, maxPx = px.coerceAtMost(256))
    if (image != null) {
        Image(image, null, Modifier.size(size).clip(radius).background(Color.White), contentScale = ContentScale.Crop)
        return
    }
    val letter = (logoText ?: brandName.trim().take(1)).ifEmpty { "Д" }.take(2).uppercase()
    Box(
        Modifier.size(size).clip(radius).background(if (onColor) Color.White.copy(alpha = 0.96f) else w.primary).clearAndSetSemantics { },
        contentAlignment = Alignment.Center,
    ) {
        Text(letter, color = if (onColor) w.primary else w.onPrimary, fontSize = (size.value * 0.46f).sp, fontWeight = FontWeight.Bold, maxLines = 1)
    }
}

/* ─────────── карточки, шапки, точки ─────────── */

@Composable
internal fun WCard(modifier: Modifier = Modifier, onClick: (() -> Unit)? = null, onClickLabel: String? = null, content: @Composable () -> Unit) {
    val w = LocalW.current
    val shape = RoundedCornerShape(16.dp)
    Box(
        modifier
            .fillMaxWidth()
            .clip(shape)
            .background(w.bg)
            .border(1.dp, w.border, shape)
            .then(if (onClick != null) Modifier.clickable(role = Role.Button, onClickLabel = onClickLabel, onClick = onClick) else Modifier),
    ) { content() }
}

/** Карточка-кнопка: заголовок, подпись, значок справа. */
@Composable
internal fun CardButton(
    title: String,
    subtitle: String?,
    onClick: () -> Unit,
    leading: (@Composable () -> Unit)? = null,
    trailing: (@Composable () -> Unit)? = null,
    dot: DotState? = null,
) {
    val w = LocalW.current
    WCard(onClick = onClick) {
        Row(Modifier.padding(horizontal = 16.dp, vertical = 14.dp), verticalAlignment = Alignment.CenterVertically) {
            if (leading != null) {
                leading()
                Spacer(Modifier.width(12.dp))
            }
            Column(Modifier.weight(1f)) {
                Text(title, color = w.text, fontSize = 15.sp, fontWeight = FontWeight.SemiBold)
                if (!subtitle.isNullOrEmpty()) {
                    Row(verticalAlignment = Alignment.Top, modifier = Modifier.padding(top = 2.dp)) {
                        if (dot != null) {
                            // Точка — у первой строки подписи, даже если подпись в две строки.
                            Box(Modifier.padding(top = 6.dp)) { Dot(dot) }
                            Spacer(Modifier.width(6.dp))
                        }
                        Text(subtitle, color = w.muted, fontSize = 13.sp, maxLines = 2, overflow = TextOverflow.Ellipsis)
                    }
                }
            }
            if (trailing != null) {
                Spacer(Modifier.width(10.dp))
                trailing()
            }
        }
    }
}

/** Значок в круге справа на карточке. */
@Composable
internal fun CardIcon(icon: ImageVector) {
    val w = LocalW.current
    Box(Modifier.size(40.dp).clip(CircleShape).background(w.primarySoft), contentAlignment = Alignment.Center) {
        Icon(icon, null, Modifier.size(21.dp), tint = w.ink)
    }
}

internal enum class DotState { ON, OFF, LIVE }

@Composable
internal fun Dot(state: DotState, size: Dp = 8.dp) {
    val w = LocalW.current
    val color = when (state) {
        DotState.ON -> w.success
        DotState.LIVE -> w.success
        DotState.OFF -> w.subtle
    }
    Box(Modifier.size(size).clip(CircleShape).background(color))
}

/** Шапка экрана: слева «Назад» (или пусто), заголовок, справа «Закрыть». */
@Composable
internal fun ViewHead(title: String, onBack: (() -> Unit)?, onClose: (() -> Unit)?, subtitle: String? = null, backLabel: String = "Назад") {
    val w = LocalW.current
    Row(
        Modifier
            .fillMaxWidth()
            .background(w.bg)
            .padding(horizontal = 6.dp, vertical = 4.dp)
            .heightIn(min = 52.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        if (onBack != null) IconBtn(WIcons.back, backLabel, onBack) else Spacer(Modifier.width(44.dp))
        Column(Modifier.weight(1f), horizontalAlignment = Alignment.CenterHorizontally) {
            Text(
                title,
                color = if (subtitle != null) w.muted else w.text,
                fontSize = if (subtitle != null) 14.sp else 16.sp,
                fontWeight = if (subtitle != null) FontWeight.Medium else FontWeight.SemiBold,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
                modifier = Modifier.semantics { heading() },
            )
        }
        if (onClose != null) IconBtn(WIcons.close, "Закрыть чат", onClose) else Spacer(Modifier.width(44.dp))
    }
    Box(Modifier.fillMaxWidth().height(1.dp).background(w.border))
}

@Composable
internal fun Skeleton(widthFraction: Float, height: Dp = 12.dp) {
    val w = LocalW.current
    Box(
        Modifier
            .padding(vertical = 6.dp)
            .fillMaxWidth(widthFraction)
            .height(height)
            .clip(RoundedCornerShape(6.dp))
            .background(w.bubble),
    )
}

@Composable
internal fun Eyebrow(text: String, modifier: Modifier = Modifier) {
    Text(text.uppercase(), color = LocalW.current.muted, fontSize = 11.5.sp, fontWeight = FontWeight.SemiBold, letterSpacing = 0.6.sp, modifier = modifier)
}

/** Пустое состояние: заголовок, подпись, кнопка. */
@Composable
internal fun EmptyNote(title: String, text: String?, icon: ImageVector? = null, action: String? = null, onAction: (() -> Unit)? = null) {
    val w = LocalW.current
    Column(
        Modifier.fillMaxWidth().padding(horizontal = 28.dp, vertical = 64.dp),
        horizontalAlignment = Alignment.CenterHorizontally,
    ) {
        if (icon != null) {
            Icon(icon, null, Modifier.size(36.dp), tint = w.subtle)
            Spacer(Modifier.height(10.dp))
        }
        Text(title, color = w.text, fontSize = 15.sp, fontWeight = FontWeight.SemiBold)
        if (text != null) Text(text, color = w.muted, fontSize = 13.5.sp, modifier = Modifier.padding(top = 4.dp), textAlign = androidx.compose.ui.text.style.TextAlign.Center)
        if (action != null && onAction != null) {
            Spacer(Modifier.height(14.dp))
            PrimaryButton(action, onAction, icon = WIcons.send)
        }
    }
}

/* ─────────── поля формы ─────────── */

@Composable
internal fun WField(
    label: String,
    value: String,
    onChange: (String) -> Unit,
    error: String? = null,
    keyboard: KeyboardType = KeyboardType.Text,
    singleLine: Boolean = true,
    minLines: Int = 1,
    maxLength: Int = 200,
) {
    val w = LocalW.current
    OutlinedTextField(
        value = value,
        onValueChange = { onChange(it.take(maxLength)) },
        label = { Text(label) },
        isError = error != null,
        supportingText = if (error != null) ({ Text(error) }) else null,
        singleLine = singleLine,
        minLines = minLines,
        keyboardOptions = KeyboardOptions(keyboardType = keyboard),
        shape = RoundedCornerShape(12.dp),
        colors = OutlinedTextFieldDefaults.colors(
            focusedBorderColor = w.ink,
            unfocusedBorderColor = w.borderStrong,
            focusedLabelColor = w.ink,
            cursorColor = w.ink,
            focusedTextColor = w.text,
            unfocusedTextColor = w.text,
            unfocusedLabelColor = w.muted,
        ),
        modifier = Modifier.fillMaxWidth(),
    )
}

@Composable
internal fun WCheck(checked: Boolean, onChange: (Boolean) -> Unit, error: Boolean = false, content: @Composable RowScope.() -> Unit) {
    val w = LocalW.current
    Row(
        Modifier
            .fillMaxWidth()
            .clip(RoundedCornerShape(8.dp))
            .clickable(role = Role.Checkbox) { onChange(!checked) },
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Checkbox(
            checked = checked,
            onCheckedChange = onChange,
            colors = CheckboxDefaults.colors(checkedColor = w.primary, checkmarkColor = w.onPrimary, uncheckedColor = if (error) w.danger else w.borderStrong),
        )
        content()
    }
}

/**
 * Две галочки по 152-ФЗ, как у виджета: «ознакомлен с политикой» и «даю
 * согласие». Ссылки в подписях открывают документ.
 */
@Composable
internal fun ConsentChecks(
    policyLabel: String?,
    consentLabel: String?,
    policyAt: Long?,
    personalAt: Long?,
    onPolicy: (Long?) -> Unit,
    onPersonal: (Long?) -> Unit,
    error: Boolean,
    onOpenDoc: (String) -> Unit,
) {
    val w = LocalW.current
    Column(verticalArrangement = Arrangement.spacedBy(2.dp)) {
        WCheck(policyAt != null, { onPolicy(if (it) System.currentTimeMillis() else null) }, error && policyAt == null) {
            Text(pdLabelText(policyLabel ?: DeskusFormat.POLICY_LABEL, onOpenDoc), color = w.text, fontSize = 13.5.sp, modifier = Modifier.weight(1f))
        }
        WCheck(personalAt != null, { onPersonal(if (it) System.currentTimeMillis() else null) }, error && personalAt == null) {
            Text(pdLabelText(consentLabel ?: DeskusFormat.CONSENT_LABEL, onOpenDoc), color = w.text, fontSize = 13.5.sp, modifier = Modifier.weight(1f))
        }
        if (error) Text("Отметьте обе галочки, чтобы продолжить", color = w.danger, fontSize = 12.5.sp, modifier = Modifier.padding(start = 12.dp))
    }
}

@Composable
private fun pdLabelText(label: String, onOpenDoc: (String) -> Unit): AnnotatedString {
    val w = LocalW.current
    return buildAnnotatedString {
        for ((text, doc) in DeskusFormat.pdLabel(label)) {
            if (doc == null) {
                append(text)
            } else {
                withLink(LinkAnnotation.Clickable(doc, TextLinkStyles(SpanStyle(color = w.ink, textDecoration = TextDecoration.Underline))) { onOpenDoc(doc) }) {
                    append(text)
                }
            }
        }
    }
}

/* ─────────── текст сообщений ─────────── */

private val URL_RE = Regex("(https?://[^\\s<>\"']+|www\\.[^\\s<>\"']+)", RegexOption.IGNORE_CASE)

/** Текст со ссылками: адреса — нажимаются и открываются в браузере. */
internal fun linkified(text: String, linkColor: Color): AnnotatedString = buildAnnotatedString {
    var last = 0
    for (m in URL_RE.findAll(text)) {
        var url = m.value.trimEnd('.', ',', ')', '!', '?', ';', ':')
        val end = m.range.first + url.length
        if (m.range.first > last) append(text.substring(last, m.range.first))
        val href = if (url.startsWith("www.", ignoreCase = true)) "https://$url" else url
        withLink(LinkAnnotation.Url(href, TextLinkStyles(SpanStyle(color = linkColor, textDecoration = TextDecoration.Underline)))) { append(url) }
        last = end
        url = ""
    }
    if (last < text.length) append(text.substring(last))
}

private val INLINE_RE = Regex("\\*\\*(.+?)\\*\\*|\\[([^\\]]+)]\\((https?://[^)\\s]+)\\)")

/** Строка ответа Нейтрона: **жирное** и [ссылки](https://…). */
internal fun aiInline(line: String, linkColor: Color, into: AnnotatedString.Builder) {
    var last = 0
    for (m in INLINE_RE.findAll(line)) {
        if (m.range.first > last) into.append(line.substring(last, m.range.first))
        if (m.groupValues[1].isNotEmpty()) {
            into.withStyle(SpanStyle(fontWeight = FontWeight.SemiBold)) { append(m.groupValues[1]) }
        } else {
            into.withLink(LinkAnnotation.Url(m.groupValues[3], TextLinkStyles(SpanStyle(color = linkColor, textDecoration = TextDecoration.Underline)))) {
                append(m.groupValues[2])
            }
        }
        last = m.range.last + 1
    }
    if (last < line.length) into.append(line.substring(last))
}

/**
 * Ответ Нейтрона: абзацы, шаги и пункты списками, **жирное**, ссылки
 * названиями — как reply-format виджета.
 */
@Composable
internal fun AiText(text: String, color: Color, linkColor: Color, style: TextStyle) {
    val blocks = text.replace("\r\n", "\n").split(Regex("\n{2,}")).map { it.trim('\n') }.filter { it.isNotBlank() }
    Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
        for (block in blocks) {
            val lines = block.split('\n')
            val annotated = buildAnnotatedString {
                lines.forEachIndexed { index, raw ->
                    if (index > 0) append('\n')
                    val line = raw.trimEnd()
                    val bullet = Regex("^\\s*[-•*]\\s+(.*)$").matchEntire(line)
                    val numbered = Regex("^\\s*(\\d+)[.)]\\s+(.*)$").matchEntire(line)
                    when {
                        bullet != null -> {
                            append("•  ")
                            aiInline(bullet.groupValues[1], linkColor, this)
                        }
                        numbered != null -> {
                            append(numbered.groupValues[1] + ".  ")
                            aiInline(numbered.groupValues[2], linkColor, this)
                        }
                        else -> aiInline(line, linkColor, this)
                    }
                }
            }
            Text(annotated, color = color, style = style)
        }
    }
}
