package ru.deskus.messenger.ui

import android.annotation.SuppressLint
import android.content.Context
import android.graphics.Color as AndroidColor
import android.webkit.JavascriptInterface
import android.webkit.WebResourceRequest
import android.webkit.WebView
import android.webkit.WebViewClient
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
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
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.clipToBounds
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.graphics.toArgb
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.viewinterop.AndroidView
import kotlinx.coroutines.delay
import ru.deskus.messenger.Deskus
import ru.deskus.messenger.DeskusArticle
import ru.deskus.messenger.DeskusFormat
import ru.deskus.messenger.DeskusHelpAnswer
import ru.deskus.messenger.DeskusKbArticle
import ru.deskus.messenger.DeskusTime
import kotlin.math.ceil
import kotlin.math.max

/* ─────────── поиск, как у виджета ─────────── */

private fun fold(value: String) = value.lowercase().replace('ё', 'е')

// Служебные слова вопроса не ищем: «как вернуть деньги» — это «вернуть деньги».
private val STOP_WORDS = (
    "как что где мне для или это при про чем чём можно нужно надо если когда почему сколько какой какая какие ли вы вам нас наш ваш есть был"
    ).split(" ").toSet()

/**
 * Статьи по словам запроса: берём статьи, где совпала хотя бы половина
 * значимых слов, лучшие — выше (matchArticles виджета).
 */
internal fun matchArticles(articles: List<DeskusKbArticle>, query: String): List<DeskusKbArticle> {
    val words = fold(query.trim()).split(Regex("[^\\p{L}\\p{N}]+")).filter { it.length > 2 && it !in STOP_WORDS }
    if (words.isEmpty()) return emptyList()
    val need = max(1, ceil(words.size / 2.0).toInt())
    return articles
        .map { article ->
            val text = fold("${article.title} ${article.summary}")
            article to words.count { word -> text.contains(word.take(max(4, word.length - 2))) }
        }
        .filter { it.second >= need }
        .sortedByDescending { it.second }
        .map { it.first }
}

/** Вопрос для Нейтрона: три слова и больше или со знаком вопроса. */
internal fun isQuestion(query: String): Boolean {
    val q = query.trim()
    return q.length >= 3 && (q.split(Regex("\\s+")).size >= 3 || q.endsWith("?"))
}

@Composable
private fun ArticleRow(a: DeskusKbArticle, onClick: () -> Unit) {
    val w = LocalW.current
    Row(
        Modifier
            .fillMaxWidth()
            .clickable(role = Role.Button, onClick = onClick)
            .padding(horizontal = 18.dp, vertical = 12.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Column(Modifier.weight(1f)) {
            Text(a.title, color = w.text, fontSize = 15.sp, fontWeight = FontWeight.Medium)
            if (a.summary.isNotBlank()) Text(a.summary, color = w.muted, fontSize = 13.sp, maxLines = 2, overflow = TextOverflow.Ellipsis, modifier = Modifier.padding(top = 2.dp))
        }
        WIcon(WIcons.chevronRight, null, tint = w.subtle, size = 17.dp)
    }
}

private sealed interface AnswerState {
    data class Loading(val q: String) : AnswerState
    data class Answered(val q: String, val data: DeskusHelpAnswer) : AnswerState
    data class None(val q: String) : AnswerState
}

@Composable
private fun AnswerCard(state: AnswerState, model: MessengerModel, actions: WindowActions) {
    val w = LocalW.current
    val shape = RoundedCornerShape(14.dp)
    Column(
        Modifier
            .padding(horizontal = 14.dp, vertical = 8.dp)
            .fillMaxWidth()
            .clip(shape)
            .background(w.primarySoft)
            .padding(14.dp),
    ) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            WIcon(WIcons.sparkles, null, tint = w.ink, size = 14.dp)
            Spacer(Modifier.width(6.dp))
            Text(if (state is AnswerState.Loading) "Готовим ответ по статьям…" else "Ответ", color = w.ink, fontSize = 12.5.sp, fontWeight = FontWeight.SemiBold)
        }
        when (state) {
            is AnswerState.Loading -> {
                Skeleton(0.86f)
                Skeleton(0.64f)
            }
            is AnswerState.Answered -> {
                Spacer(Modifier.height(8.dp))
                AiText(state.data.text, w.text, w.ink, TextStyle(fontSize = 14.5.sp, lineHeight = 21.sp))
                for (source in state.data.sources) {
                    val label = if (source.heading != null) "${source.title} › ${source.heading}" else source.title
                    Row(
                        Modifier
                            .padding(top = 8.dp)
                            .fillMaxWidth()
                            .clip(RoundedCornerShape(10.dp))
                            .background(w.bg)
                            .clickable(role = Role.Button) {
                                if (source.href != null) actions.openUrl(source.href) else model.openArticle(source.articleId)
                            }
                            .padding(horizontal = 12.dp, vertical = 10.dp),
                        verticalAlignment = Alignment.CenterVertically,
                    ) {
                        Text(label, color = w.text, fontSize = 13.5.sp, maxLines = 1, overflow = TextOverflow.Ellipsis, modifier = Modifier.weight(1f))
                        WIcon(if (source.href != null) WIcons.external else WIcons.chevronRight, null, tint = w.subtle, size = 15.dp)
                    }
                }
                Text("Ответ ИИ по статьям справки", color = w.muted, fontSize = 11.5.sp, modifier = Modifier.padding(top = 10.dp))
            }
            is AnswerState.None -> Unit
        }
    }
}

/* ─────────── «Помощь» ─────────── */

@Composable
internal fun HelpScreen(model: MessengerModel, collection: String?, actions: WindowActions, onBack: (() -> Unit)?) {
    val w = LocalW.current
    val kb = model.kb
    val query = model.helpQuery
    val section = kb.sections.firstOrNull { it.id == collection }
    val words = fold(query.trim()).split(Regex("\\s+")).filter { it.isNotEmpty() }
    val results = if (words.isNotEmpty()) matchArticles(kb.articles, query) else emptyList()
    val ai = kb.aiAnswers
    var asked by remember { mutableStateOf<String?>(null) }
    var answer by remember { mutableStateOf<AnswerState?>(null) }

    // Вопрос Нейтрону — после паузы в печати (для вопросов обычными словами) или по «Найти».
    LaunchedEffect(query, ai) {
        if (!ai || !isQuestion(query)) return@LaunchedEffect
        delay(1_200)
        asked = query.trim()
    }
    LaunchedEffect(asked) {
        val q = asked ?: return@LaunchedEffect
        answer = AnswerState.Loading(q)
        val data = model.askHelp(q)
        answer = if (data != null) AnswerState.Answered(q, data) else AnswerState.None(q)
    }
    LaunchedEffect(Unit) { if (kb.status == KbState.Status.IDLE) model.loadKb() }

    val currentQ = query.trim()
    val shown = if (!ai || asked != currentQ) null else answer?.takeIf {
        (it is AnswerState.Answered && it.q == currentQ) || (it is AnswerState.Loading && it.q == currentQ)
    }

    Column(Modifier.fillMaxSize().background(w.bg)) {
        ViewHead(
            section?.title ?: "Помощь",
            onBack = if (section != null) ({ model.back(); Unit }) else onBack,
            onClose = actions.close,
            backLabel = if (section != null) "К разделам" else "Назад",
        )
        // Поле поиска.
        Row(
            Modifier
                .padding(horizontal = 14.dp, vertical = 10.dp)
                .fillMaxWidth()
                .clip(RoundedCornerShape(12.dp))
                .background(w.canvas)
                .border(1.dp, w.border, RoundedCornerShape(12.dp))
                .heightIn(min = 46.dp)
                .padding(start = 12.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            WIcon(WIcons.search, null, tint = w.muted, size = 17.dp)
            Spacer(Modifier.width(8.dp))
            Box(Modifier.weight(1f).padding(vertical = 12.dp)) {
                if (query.isEmpty()) Text(if (ai) "Спросите или найдите статью" else "Поиск по статьям", color = w.subtle, fontSize = 15.sp)
                BasicTextField(
                    value = query,
                    onValueChange = { model.helpQuery = it.take(200) },
                    singleLine = true,
                    textStyle = TextStyle(color = w.text, fontSize = 15.sp),
                    cursorBrush = SolidColor(w.ink),
                    keyboardOptions = KeyboardOptions(imeAction = ImeAction.Search),
                    keyboardActions = KeyboardActions(onSearch = { if (ai && query.trim().length >= 3) asked = query.trim() }),
                    modifier = Modifier.fillMaxWidth().semantics { contentDescription = "Поиск по статьям" },
                )
            }
            if (query.isNotEmpty()) IconBtn(WIcons.close, "Очистить поиск", { model.helpQuery = "" }, tint = w.muted, size = 16.dp)
        }
        Column(Modifier.fillMaxSize().verticalScroll(rememberScrollState())) {
            when {
                kb.status == KbState.Status.LOADING || kb.status == KbState.Status.IDLE -> Column(Modifier.padding(18.dp)) {
                    Skeleton(0.66f)
                    Skeleton(0.52f)
                    Skeleton(0.6f)
                }
                kb.status == KbState.Status.UNAVAILABLE || kb.articles.isEmpty() -> EmptyNote(
                    "Статей пока нет",
                    "Напишите нам — ответим на ваш вопрос.",
                    action = if (model.canWrite) "Написать нам" else null,
                    onAction = { model.openConversation(null) },
                )
                words.isNotEmpty() -> {
                    shown?.let { AnswerCard(it, model, actions) }
                    if (results.isNotEmpty()) {
                        Eyebrow("${results.size} ${DeskusFormat.plural(results.size, "статья", "статьи", "статей")}", Modifier.padding(start = 18.dp, top = 8.dp, bottom = 4.dp))
                        for (a in results) ArticleRow(a) { model.openArticle(a.id) }
                    } else if (shown == null) {
                        EmptyNote(
                            "Ничего не найдено",
                            "Попробуйте другие слова" + if (model.canWrite) " или напишите нам — поможем разобраться." else ".",
                            action = if (model.canWrite) "Написать нам" else null,
                            onAction = { model.openConversation(null) },
                        )
                    }
                }
                section != null -> {
                    val list = kb.articles.filter { if (section.id == "none") it.sectionId == null else it.sectionId == section.id }
                    for (a in list) ArticleRow(a) { model.openArticle(a.id) }
                }
                kb.sections.isNotEmpty() -> for (s in kb.sections) {
                    Row(
                        Modifier
                            .fillMaxWidth()
                            .clickable(role = Role.Button) { model.push(Screen.Help(s.id)) }
                            .padding(horizontal = 18.dp, vertical = 12.dp),
                        verticalAlignment = Alignment.CenterVertically,
                    ) {
                        Box(Modifier.size(38.dp).clip(RoundedCornerShape(10.dp)).background(w.primarySoft), contentAlignment = Alignment.Center) {
                            WIcon(WIcons.book, null, tint = w.ink, size = 19.dp)
                        }
                        Spacer(Modifier.width(12.dp))
                        Column(Modifier.weight(1f)) {
                            Text(s.title, color = w.text, fontSize = 15.sp, fontWeight = FontWeight.Medium)
                            Text(
                                (if (s.description.isNotBlank()) "${s.description} · " else "") + "${s.count} ${DeskusFormat.plural(s.count, "статья", "статьи", "статей")}",
                                color = w.muted, fontSize = 13.sp, maxLines = 1, overflow = TextOverflow.Ellipsis,
                            )
                        }
                        WIcon(WIcons.chevronRight, null, tint = w.subtle, size = 17.dp)
                    }
                }
                else -> for (a in kb.articles) ArticleRow(a) { model.openArticle(a.id) }
            }
            Spacer(Modifier.height(24.dp))
        }
    }
}

/* ─────────── Статья ─────────── */

@Composable
internal fun ArticleScreen(model: MessengerModel, id: String, actions: WindowActions, onBack: () -> Unit) {
    val w = LocalW.current
    val kb = model.kb
    val article = kb.article?.takeIf { it.id == id }
    val listed = kb.articles.firstOrNull { it.id == id }
    val sectionTitle = article?.sectionTitle ?: kb.sections.firstOrNull { it.id == listed?.sectionId }?.title ?: "Помощь"
    val vote = kb.votes[id]
    Column(Modifier.fillMaxSize().background(w.bg)) {
        ViewHead(sectionTitle, onBack, actions.close, subtitle = "")
        Column(Modifier.fillMaxSize().verticalScroll(rememberScrollState()).padding(horizontal = 20.dp, vertical = 16.dp)) {
            when {
                kb.articleLoading -> {
                    Skeleton(0.8f, 20.dp)
                    Skeleton(0.4f)
                    Skeleton(1f)
                    Skeleton(0.9f)
                }
                article == null -> EmptyNote("Статья недоступна", "Возможно, её сняли с публикации.")
                else -> {
                    Text(article.title, color = w.text, fontSize = 22.sp, fontWeight = FontWeight.Bold, lineHeight = 28.sp, modifier = Modifier.semantics { heading() })
                    Text(
                        listOfNotNull(DeskusTime.updatedLabel(article.updatedAt), "${article.minutes} мин чтения").joinToString(" · "),
                        color = w.muted, fontSize = 12.5.sp, modifier = Modifier.padding(top = 6.dp),
                    )
                    if (article.summary.isNotBlank()) Text(article.summary, color = w.text, fontSize = 15.sp, lineHeight = 22.sp, modifier = Modifier.padding(top = 12.dp))
                    ArticleBody(article, actions)
                    // «Статья помогла?»
                    Row(
                        Modifier
                            .padding(top = 20.dp)
                            .fillMaxWidth()
                            .clip(RoundedCornerShape(14.dp))
                            .background(w.canvas)
                            .padding(horizontal = 14.dp, vertical = 8.dp)
                            .heightIn(min = 44.dp),
                        verticalAlignment = Alignment.CenterVertically,
                    ) {
                        if (vote != null) {
                            Text(if (vote) "Спасибо за отзыв!" else "Спасибо! Передадим авторам — статью доработаем.", color = w.muted, fontSize = 14.sp)
                        } else {
                            Text("Статья помогла?", color = w.text, fontSize = 14.sp, modifier = Modifier.weight(1f))
                            VoteButton("👍", "Да, помогла") { model.vote(id, true) }
                            Spacer(Modifier.width(6.dp))
                            VoteButton("👎", "Нет, не помогла") { model.vote(id, false) }
                        }
                    }
                    if (model.canWrite) {
                        Spacer(Modifier.height(16.dp))
                        CardButton(
                            title = "Не нашли ответ?",
                            subtitle = "Напишите нам — поможем разобраться",
                            onClick = { model.openConversation(null) },
                            trailing = { CardIcon(WIcons.send) },
                        )
                    }
                }
            }
        }
    }
}

@Composable
private fun VoteButton(emoji: String, label: String, onClick: () -> Unit) {
    val w = LocalW.current
    Box(
        Modifier
            .size(44.dp)
            .clip(CircleShape)
            .background(w.bg)
            .clickable(role = Role.Button, onClick = onClick)
            .semantics { contentDescription = label },
        contentAlignment = Alignment.Center,
    ) { Text(emoji, fontSize = 20.sp) }
}

/** HTML тела статьи из блоков — в цветах темы, шрифт по масштабу шрифта системы. */
internal fun articleHtml(article: DeskusArticle, w: WColors, fontScale: Float): String {
    fun css(c: androidx.compose.ui.graphics.Color): String = String.format("#%06X", c.toArgb() and 0xFFFFFF)
    fun esc(value: String) = value.replace("&", "&amp;").replace("<", "&lt;").replace(">", "&gt;").replace("\"", "&quot;")
    val body = StringBuilder()
    for (block in article.blocks) {
        val d = block.data
        when (block.type) {
            "rich_text" -> body.append("<div class=\"rt\">").append(d["html"].orEmpty()).append("</div>")
            "image", "gif" -> d["url"]?.takeIf { it.isNotBlank() }?.let {
                body.append("<img src=\"").append(esc(it)).append("\" alt=\"").append(esc(d["caption"].orEmpty())).append("\" loading=\"lazy\">")
            }
            "video_embed" -> (d["url"] ?: d["embedUrl"])?.takeIf { it.isNotBlank() }?.let {
                body.append("<div class=\"video\"><iframe src=\"").append(esc(it)).append("\" allowfullscreen></iframe></div>")
            }
            "button" -> d["href"]?.takeIf { it.isNotBlank() }?.let {
                body.append("<p><a class=\"btn\" href=\"").append(esc(it)).append("\">").append(esc(d["label"] ?: "Открыть")).append("</a></p>")
            }
        }
    }
    val size = 15 * fontScale
    return """<!DOCTYPE html><html><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<style>
html,body{margin:0;padding:0;background:${css(w.bg)};color:${css(w.text)};font-family:sans-serif;font-size:${size}px;line-height:1.55;word-wrap:break-word;overflow-wrap:anywhere}
a{color:${css(w.ink)}}
img{max-width:100%;height:auto;border-radius:10px;margin:10px 0;display:block}
h1,h2,h3,h4{line-height:1.3;margin:1.1em 0 .4em}
p{margin:.6em 0}
ul,ol{padding-left:1.3em}
blockquote{margin:.8em 0;padding:.2em 0 .2em .9em;border-left:3px solid ${css(w.border)};color:${css(w.muted)}}
pre,code{background:${css(w.canvas)};border-radius:6px;padding:.1em .3em;font-size:.92em}
pre{padding:.7em;overflow:auto}
table{border-collapse:collapse;max-width:100%;display:block;overflow:auto}
td,th{border:1px solid ${css(w.border)};padding:6px 8px}
hr{border:0;border-top:1px solid ${css(w.border)}}
.video{position:relative;padding-top:56.25%;margin:10px 0}
.video iframe{position:absolute;inset:0;width:100%;height:100%;border:0;border-radius:10px}
.btn{display:inline-block;background:${css(w.primary)};color:${css(w.onPrimary)};text-decoration:none;padding:10px 16px;border-radius:12px;font-weight:600}
</style></head><body>$body
<script>(function(){function h(){try{DeskusArticle.height(Math.ceil(document.documentElement.scrollHeight));}catch(e){}}
window.addEventListener('load',h);document.querySelectorAll('img').forEach(function(i){i.addEventListener('load',h)});
if(window.ResizeObserver){new ResizeObserver(h).observe(document.body)}h();})();</script></body></html>"""
}

/** Мост статьи: высота содержимого — чтобы WebView встал в прокрутку экрана целиком. */
internal class ArticleBridge(private val onHeight: (Int) -> Unit) {
    @JavascriptInterface
    fun height(value: Int) = onHeight(value)
}

@SuppressLint("SetJavaScriptEnabled")
@Composable
private fun ArticleBody(article: DeskusArticle, actions: WindowActions) {
    val w = LocalW.current
    val density = LocalDensity.current
    val fontScale = density.fontScale
    var heightCss by remember(article.id) { mutableIntStateOf(0) }
    val html = remember(article, w, fontScale) { articleHtml(article, w, fontScale) }
    val baseUrl = Deskus.client?.host ?: "https://app.deskus.ru"
    AndroidView(
        factory = { context: Context ->
            WebView(context).apply {
                setBackgroundColor(AndroidColor.TRANSPARENT)
                settings.javaScriptEnabled = true
                settings.domStorageEnabled = false
                settings.textZoom = 100
                isVerticalScrollBarEnabled = false
                isHorizontalScrollBarEnabled = false
                overScrollMode = android.view.View.OVER_SCROLL_NEVER
                // Тело статьи не прокручивается само: прокручивается экран, а WebView — во всю высоту текста.
                setOnScrollChangeListener { view, _, y, _, _ -> if (y != 0) view.scrollTo(0, 0) }
                addJavascriptInterface(ArticleBridge { h -> post { heightCss = h; scrollTo(0, 0) } }, "DeskusArticle")
                webViewClient = object : WebViewClient() {
                    override fun shouldOverrideUrlLoading(view: WebView, request: WebResourceRequest): Boolean {
                        // Ссылки статьи — в браузере, не внутри окна чата.
                        actions.openUrl(request.url.toString())
                        return true
                    }
                }
                tag = html
                loadDataWithBaseURL(baseUrl, html, "text/html", "utf-8", null)
            }
        },
        update = { view ->
            if (view.tag != html) {
                view.tag = html
                view.loadDataWithBaseURL(baseUrl, html, "text/html", "utf-8", null)
            }
        },
        onRelease = { view ->
            view.removeJavascriptInterface("DeskusArticle")
            view.destroy()
        },
        modifier = Modifier
            .padding(top = 8.dp)
            .fillMaxWidth()
            .height(if (heightCss > 0) heightCss.dp else 120.dp)
            .clipToBounds(),
    )
}
