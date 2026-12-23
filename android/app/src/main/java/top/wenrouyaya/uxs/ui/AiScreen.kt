package top.wenrouyaya.uxs.ui

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Button
import androidx.compose.material3.ListItem
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.RadioButton
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.input.PasswordVisualTransformation
import androidx.compose.ui.unit.dp
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import top.wenrouyaya.uxs.app.AppModel
import top.wenrouyaya.uxs.core.CourseOptionStops
import top.wenrouyaya.uxs.core.DeepSeekConfig
import top.wenrouyaya.uxs.quiz.AnswerCache
import top.wenrouyaya.uxs.quiz.Solver

/** AI 设置: DeepSeek API only (user, 2026-12-23). */
@Composable
fun AiScreen(model: AppModel) {
    val config = model.config
    val ds = config.deepseek
    val scope = rememberCoroutineScope()
    var keyDraft by remember { mutableStateOf("") }
    var keyMessage by remember { mutableStateOf<String?>(null) }
    var baseDraft by remember(ds.baseUrl) { mutableStateOf(ds.baseUrl) }
    var customModel by remember(ds.model) { mutableStateOf(if (ds.model in ds.models) "" else ds.model) }
    var testState by remember { mutableStateOf<String?>(null) }
    var concurrencyDraft by remember(config.general.concurrency) { mutableStateOf(config.general.concurrency.toString()) }
    var batchDraft by remember(config.general.batchSize) { mutableStateOf(config.general.batchSize.toString()) }
    var confirmClearCache by remember { mutableStateOf(false) }
    var confirmDeleteKey by remember { mutableStateOf(false) }
    val hasKey = remember(model.keyRevision) { model.apiKey() != null }

    fun setDeepSeek(change: (DeepSeekConfig) -> DeepSeekConfig) = model.update { it.copy(deepseek = change(it.deepseek)) }

    Column(Modifier.fillMaxSize().verticalScroll(rememberScrollState())) {
        PageTitle("AI 设置")
        Footnote("本软件的 AI 答题只使用 DeepSeek API。题目内容由用户设备直接发送到 DeepSeek，费用由用户的 DeepSeek 账户承担。")

        SectionTitle("服务商")
        ValueRow("服务商", DeepSeekConfig.NAME)
        OutlinedTextField(
            value = baseDraft,
            onValueChange = { baseDraft = it },
            label = { Text("接口地址") },
            singleLine = true,
            modifier = Modifier.fillMaxWidth().padding(horizontal = 16.dp),
        )
        Row(Modifier.padding(horizontal = 8.dp)) {
            TextButton(onClick = { setDeepSeek { it.copy(baseUrl = baseDraft.trim().ifEmpty { model.defaultBaseUrl }) } }) { Text("保存地址") }
            TextButton(onClick = {
                baseDraft = model.defaultBaseUrl
                setDeepSeek { it.copy(baseUrl = model.defaultBaseUrl) }
            }) { Text("恢复默认") }
        }

        SectionTitle("模型")
        for (name in ds.models) {
            ListItem(
                headlineContent = { Text(name) },
                leadingContent = { RadioButton(selected = ds.model == name, onClick = { setDeepSeek { it.copy(model = name) } }) },
            )
        }
        OutlinedTextField(
            value = customModel,
            onValueChange = { customModel = it },
            label = { Text("自定义模型名称") },
            singleLine = true,
            modifier = Modifier.fillMaxWidth().padding(horizontal = 16.dp),
        )
        TextButton(
            onClick = { customModel.trim().takeIf { it.isNotEmpty() }?.let { m -> setDeepSeek { it.copy(model = m) } } },
            modifier = Modifier.padding(horizontal = 8.dp),
        ) { Text("使用自定义模型") }
        Footnote("当前模型：${ds.model}。带图片的题需要模型支持识图。")

        SectionTitle("API Key")
        Footnote(if (hasKey) "已保存（仅存于本机加密存储）。" else "尚未保存 API Key，未配置时不能自动答题。")
        OutlinedTextField(
            value = keyDraft,
            onValueChange = { keyDraft = it },
            label = { Text(if (hasKey) "输入新的 API Key 以替换" else "API Key") },
            singleLine = true,
            visualTransformation = PasswordVisualTransformation(),
            keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Password),
            modifier = Modifier.fillMaxWidth().padding(horizontal = 16.dp),
        )
        Row(Modifier.padding(horizontal = 16.dp, vertical = 8.dp), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            Button(onClick = {
                keyMessage = try {
                    if (keyDraft.isBlank()) "请输入 API Key" else {
                        model.setApiKey(keyDraft)
                        keyDraft = ""
                        "已保存"
                    }
                } catch (e: Exception) {
                    e.message
                }
            }) { Text("保存 API Key") }
            OutlinedButton(onClick = { confirmDeleteKey = true }, enabled = hasKey) { Text("删除") }
        }
        keyMessage?.let { Footnote(it) }

        SectionTitle("测试连接")
        Row(Modifier.padding(horizontal = 16.dp), verticalAlignment = Alignment.CenterVertically) {
            OutlinedButton(enabled = testState != "测试中…", onClick = {
                testState = "测试中…"
                val snapshot = model.providerSnapshot()
                val general = model.config.general
                scope.launch {
                    testState = try {
                        withContext(Dispatchers.Default) { Solver.checkModel(snapshot, general) }
                        "连接成功：模型 ${snapshot.config.model} 可以正常作答"
                    } catch (e: Exception) {
                        "连接失败：${Solver.describe(e)}"
                    }
                }
            }) { Text("测试连接") }
        }
        testState?.let { Footnote(it) }

        SectionTitle("请求")
        Row(Modifier.padding(horizontal = 16.dp), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            OutlinedTextField(
                value = concurrencyDraft,
                onValueChange = { concurrencyDraft = it.filter(Char::isDigit).take(3) },
                label = { Text("请求并发数") },
                singleLine = true,
                keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Number),
                modifier = Modifier.weight(1f),
            )
            OutlinedTextField(
                value = batchDraft,
                onValueChange = { batchDraft = it.filter(Char::isDigit).take(3) },
                label = { Text("每批题数") },
                singleLine = true,
                keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Number),
                modifier = Modifier.weight(1f),
            )
        }
        TextButton(onClick = {
            val c = CourseOptionStops.clampedConcurrency(concurrencyDraft.toIntOrNull())
            val b = CourseOptionStops.clampedBatch(batchDraft.toIntOrNull())
            concurrencyDraft = c.toString()
            batchDraft = b.toString()
            model.update { it.copy(general = it.general.copy(concurrency = c, batchSize = b)) }
        }, modifier = Modifier.padding(horizontal = 8.dp)) { Text("保存") }
        Footnote("请求并发数默认 10，遇到限流会自动改为逐个重试；每批题数默认 5。范围 1–50，从下一次答题开始生效。")

        SectionTitle("本地答案缓存")
        SwitchRow("本地答案缓存", config.answerCache, "已缓存 ${AnswerCache.shared.count} 题") { on -> model.update { it.copy(answerCache = on) } }
        TextButton(onClick = { confirmClearCache = true }, modifier = Modifier.padding(horizontal = 8.dp)) { Text("清空答案缓存") }
        Footnote("通过自查的答案按题目内容保存在本机，同样的题再次出现时直接使用，不再询问模型。带图片的题不缓存。")

        SectionTitle("任务点与提交")
        val o = config.options
        SwitchRow("讨论任务点自动回帖", o.autoDiscuss) { v -> model.update { it.copy(options = it.options.copy(autoDiscuss = v)) } }
        SwitchRow("观看时长任务保留倍速", o.keepSpeedOnWatchDuration) { v -> model.update { it.copy(options = it.options.copy(keepSpeedOnWatchDuration = v)) } }
        SwitchRow("作业全部作答后自动提交", o.autoSubmitWork) { v -> model.update { it.copy(options = it.options.copy(autoSubmitWork = v)) } }
        SwitchRow("提交前复核", o.reviewBeforeSubmit) { v -> model.update { it.copy(options = it.options.copy(reviewBeforeSubmit = v)) } }
        SwitchRow("无任务点标记的测验也作答", o.answerUnmarkedQuiz) { v -> model.update { it.copy(options = it.options.copy(answerUnmarkedQuiz = v)) } }
        Footnote("「作业全部作答后自动提交」默认开启，其余开关默认关闭；下次打开课程或作业页面时生效。章节测验填写完成后会自动提交；考试需要用户手动提交。模型答案可能有误，请用户自行核对。")
        Text("", modifier = Modifier.padding(bottom = 24.dp), style = MaterialTheme.typography.bodySmall)
    }

    if (confirmClearCache) {
        OverlayDialog("清空答案缓存？", onDismiss = { confirmClearCache = false }, buttons = {
            TextButton(onClick = { confirmClearCache = false }) { Text("取消") }
            TextButton(onClick = {
                AnswerCache.shared.clear()
                confirmClearCache = false
            }) { Text("清空") }
        }) { Text("本机保存的全部答案都会删除，之后的题目都会重新询问模型。") }
    }
    if (confirmDeleteKey) {
        OverlayDialog("删除 API Key？", onDismiss = { confirmDeleteKey = false }, buttons = {
            TextButton(onClick = { confirmDeleteKey = false }) { Text("取消") }
            TextButton(onClick = {
                keyMessage = try {
                    model.setApiKey("")
                    "已删除"
                } catch (e: Exception) {
                    e.message
                }
                confirmDeleteKey = false
            }) { Text("删除") }
        }) { Text("删除后不能自动答题，直到用户重新保存 API Key。") }
    }
}
