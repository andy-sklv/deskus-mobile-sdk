package ru.deskus.messenger.ui

import androidx.activity.compose.BackHandler
import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.isImeVisible
import androidx.compose.foundation.layout.navigationBars
import androidx.compose.ui.semantics.Role
import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.WindowInsetsSides
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.only
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawing
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBars
import androidx.compose.foundation.layout.windowInsetsPadding
import androidx.compose.foundation.layout.windowInsetsTopHeight
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Badge
import androidx.compose.material3.BadgedBox
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.NavigationBar
import androidx.compose.material3.NavigationBarItem
import androidx.compose.material3.NavigationBarItemDefaults
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import kotlinx.coroutines.delay
import ru.deskus.messenger.DeskusAppearance
import ru.deskus.messenger.DeskusPalette
import ru.deskus.messenger.DeskusSection
import ru.deskus.messenger.DeskusTheme
import ru.deskus.messenger.Palettes

/** Тёмная ли тема окна: из кода, из кабинета, иначе — как в системе (меняется на лету). */
@Composable
internal fun isDark(model: MessengerModel, appearance: DeskusAppearance?): Boolean {
    val theme = appearance?.theme ?: model.config?.appearance?.theme ?: DeskusTheme.SYSTEM
    val system = isSystemInDarkTheme()
    return when (theme) {
        DeskusTheme.DARK -> true
        DeskusTheme.LIGHT -> false
        DeskusTheme.SYSTEM -> system
    }
}

internal fun paletteFor(model: MessengerModel, appearance: DeskusAppearance?, dark: Boolean): DeskusPalette {
    val palettes = Palettes.effective(model.config, appearance)
    return if (dark) palettes.dark else palettes.light
}

private fun sectionIcon(section: DeskusSection) = when (section) {
    DeskusSection.HOME -> WIcons.home
    DeskusSection.MESSAGES -> WIcons.messages
    DeskusSection.HELP -> WIcons.help
    DeskusSection.CONTACTS -> WIcons.contacts
}

/** Окно чата: экран сверху стека, вкладки снизу (у «Чата с разделами»), подсказки. */
@OptIn(ExperimentalLayoutApi::class)
@Composable
internal fun MessengerRoot(model: MessengerModel, appearance: DeskusAppearance?, actions: WindowActions) {
    val dark = isDark(model, appearance)
    val palette = paletteFor(model, appearance, dark)
    DeskusWindowTheme(palette, dark) {
        val w = LocalW.current
        val config = model.config
        val chatOnly = model.isChatOnly(config)
        LaunchedEffect(chatOnly, appearance?.sections) { model.onModeChanged() }
        BackHandler(enabled = model.stack.size > 1) { model.back() }
        val current = model.current
        val tabs = model.tabs(config)
        val section = model.sectionOf(current)
        // Клавиатура открыта — вкладки прячем, место отдаём полю ввода.
        val showTabs = !chatOnly && section != null && tabs.size > 1 && model.stack.size == 1 && !WindowInsets.isImeVisible
        val heroTop = current == Screen.Home && config != null

        Column(Modifier.fillMaxSize().background(w.bg)) {
            // Полоса под строкой состояния — в цвет верха экрана.
            Spacer(Modifier.fillMaxWidth().windowInsetsTopHeight(WindowInsets.statusBars).background(if (heroTop) w.primary else w.bg))
            Box(
                Modifier
                    .weight(1f)
                    .fillMaxWidth()
                    .windowInsetsPadding(WindowInsets.safeDrawing.only(if (showTabs) WindowInsetsSides.Horizontal else WindowInsetsSides.Horizontal + WindowInsetsSides.Bottom)),
            ) {
                when {
                    config == null && model.loadError != null -> ErrorState(model.loadError!!, onRetry = model::load, onClose = actions.close)
                    config == null || current == null -> Box(Modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
                        CircularProgressIndicator(color = w.ink)
                    }
                    else -> AnimatedContent(
                        targetState = current,
                        transitionSpec = { fadeIn() togetherWith fadeOut() },
                        label = "screen",
                        contentKey = { it.toString() },
                    ) { screen ->
                        val onBack: (() -> Unit)? = if (model.stack.size > 1) ({ model.back() }) else null
                        when (screen) {
                            Screen.Home -> HomeScreen(model, actions)
                            Screen.Messages -> MessagesScreen(model, actions, onBack)
                            Screen.Chat -> ChatScreen(model, actions, onBack)
                            is Screen.Help -> HelpScreen(model, screen.collection, actions, onBack)
                            is Screen.Article -> ArticleScreen(model, screen.id, actions) { model.back() }
                            Screen.Contacts -> ContactsScreen(model, actions, onBack)
                        }
                    }
                }
                Snack(model)
            }
            if (showTabs) {
                NavigationBar(
                    containerColor = w.bg,
                    tonalElevation = 0.dp,
                    windowInsets = WindowInsets.navigationBars.only(WindowInsetsSides.Bottom + WindowInsetsSides.Horizontal),
                ) {
                    for (tab in tabs) {
                        val unread = if (tab == DeskusSection.MESSAGES) model.unreadTotal else 0
                        NavigationBarItem(
                            selected = tab == section,
                            onClick = { model.tab(tab) },
                            icon = {
                                BadgedBox(badge = { if (unread > 0) Badge { Text(if (unread > 9) "9+" else unread.toString()) } }) {
                                    Icon(sectionIcon(tab), null, Modifier.size(22.dp))
                                }
                            },
                            label = { Text(tab.title, fontSize = 12.sp) },
                            colors = NavigationBarItemDefaults.colors(
                                selectedIconColor = w.ink,
                                selectedTextColor = w.ink,
                                indicatorColor = w.primarySoft,
                                unselectedIconColor = w.muted,
                                unselectedTextColor = w.muted,
                            ),
                        )
                    }
                }
            }
        }
    }
}

@Composable
private fun ErrorState(text: String, onRetry: () -> Unit, onClose: () -> Unit) {
    val w = LocalW.current
    Column(
        Modifier.fillMaxSize().padding(32.dp),
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.Center,
    ) {
        Text(text, color = w.text, fontSize = 16.sp, textAlign = TextAlign.Center)
        Spacer(Modifier.height(18.dp))
        PrimaryButton("Повторить", onRetry, icon = WIcons.refresh)
        Spacer(Modifier.height(8.dp))
        Text(
            "Закрыть",
            color = w.ink,
            fontSize = 15.sp,
            modifier = Modifier.clip(RoundedCornerShape(8.dp)).clickable(role = Role.Button, onClick = onClose).padding(12.dp),
        )
    }
}

/** Подсказка внизу окна на 2,4 с — как snack виджета. */
@Composable
private fun androidx.compose.foundation.layout.BoxScope.Snack(model: MessengerModel) {
    val snack = model.snack
    LaunchedEffect(snack) {
        if (snack != null) {
            delay(2_400)
            if (model.snack == snack) model.clearSnack()
        }
    }
    AnimatedVisibility(visible = snack != null, enter = fadeIn(), exit = fadeOut(), modifier = Modifier.align(Alignment.BottomCenter).padding(bottom = 88.dp, start = 24.dp, end = 24.dp)) {
        Text(
            snack?.second.orEmpty(),
            color = Color.White,
            fontSize = 14.sp,
            textAlign = TextAlign.Center,
            modifier = Modifier
                .clip(RoundedCornerShape(12.dp))
                .background(Color(0xE6202833))
                .padding(horizontal = 16.dp, vertical = 10.dp)
                .semantics { liveRegion = LiveRegionMode.Polite },
        )
    }
}
