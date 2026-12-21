import Foundation

/// 1.2 Beta (27): answering through the DeepSeek web page (experimental, default off). Port of
/// src-tauri/src/core/quiz/web/deepseek.rs (Nuwanda218, GPL-3.0) with the iOS rules:
/// - only 章节测验 / 作业 (考试 and every other page stay on the API — `DeepSeekRouting`);
/// - plain-text questions only, batched and prompted exactly like the API path (`Batcher`,
///   `PromptBuilder` with 1.1's page_N aliases), sent one batch at a time;
/// - questions with pictures go to the API when one is configured, else they are skipped + logged;
/// - replies go through 1.1's answer self-check unchanged (one re-ask of failing questions);
/// - a failed batch shows a native hint offering 「切回 API」 and ends the web part of this solve
///   (the remaining batches are not sent; nothing is retried automatically).
/// The model's text is never written to the log (desktop: only sizes / codes). Main-actor bound
/// (it drives the DeepSeek web view); the API part for picture questions runs off the main actor.
@MainActor
enum DeepSeekSolver {
    /// Whether this solve goes to the web page: the mode, and the page of the account that asked.
    static func usesWeb(accountID: UUID?) async -> Bool {
        let mode = DeepSeekWeb.shared.mode
        guard mode == .deepseekWeb else { return false }
        var page: PageType?
        if let accountID, let session = AppModel.shared.sessions[accountID] {
            page = URLClassifier.classify(session.webView.url)
        }
        if let reason = DeepSeekRouting.apiReason(mode: mode, page: page) {
            logInfo("答题方式为 DeepSeek 网页版，但\(reason)")
        }
        return DeepSeekRouting.usesWeb(mode: mode, page: page)
    }

    private static func apiConfigured(_ snapshot: ProviderSnapshot?) -> Bool {
        guard let snapshot else { return false }
        let provider = snapshot.provider
        let chosen = provider.chosenModel.map { $0 >= 0 && $0 < provider.models.count } ?? false
        let key = !(snapshot.apiKey ?? "").trimmingCharacters(in: .whitespaces).isEmpty
        return DeepSeekRouting.apiConfigured(providerID: snapshot.id, modelChosen: chosen, hasKey: key)
    }

    static func solveFolio(_ snapshot: ProviderSnapshot?, folio: Folio, general: GeneralConfig, allowPartial: Bool,
                           observer: SolveObserver?) async throws -> [AnswerItem] {
        let (aliased, original) = QuestionAliases.apply(folio)
        let parts = DeepSeekRouting.split(aliased)
        let webBatches = try parts.text.map { try Batcher.prepare($0, size: general.batchSize) } ?? []
        let useAPIForImages = parts.images != nil && apiConfigured(snapshot)
        let questionCount = webBatches.reduce(0) { $0 + $1.questions.count } + parts.imageIDs.count
        logInfo("DeepSeek 网页版答题：文字题 \(questionCount - parts.imageIDs.count) 道（\(webBatches.count) 批，逐批发送），含图片的题 \(parts.imageIDs.count) 道\(parts.imageIDs.isEmpty ? "" : (useAPIForImages ? "改用 API" : "（未配置 API，跳过）"))")
        await observer?.started(questionCount, webBatches.count + (useAPIForImages ? 1 : 0))

        var answers: [AnswerItem] = []
        var failures: [String] = []
        var stopped: DeepSeekFailure?

        for batch in webBatches {
            let first = original[batch.firstID] ?? batch.firstID
            let last = original[batch.lastID] ?? batch.lastID
            if let stopped {
                failures.append("题号 \(first)–\(last) 未发送（DeepSeek 网页版\(stopped.logText)）")
                await observer?.batchFinished(0, true)
                continue
            }
            let outcome = await solveBatch(batch, original: original)
            answers += outcome.answers
            if let failure = outcome.failure {
                stopped = failure
                logWarn("DeepSeek 网页版：题号 \(first)–\(last) \(failure.logText)，本次不再发送后面的批次")
                DeepSeekWeb.shared.post(failure)
            }
            if let error = outcome.error {
                failures.append("题号 \(first)–\(last) 求解失败，未提交答案: \(error)")
            }
            await observer?.batchFinished(outcome.answers.count, outcome.answers.isEmpty)
        }

        if let images = parts.images {
            let list = parts.imageIDs.map { original[$0] ?? $0 }.joined(separator: "、")
            if useAPIForImages, let snapshot {
                logInfo("含图片的题（\(list)）DeepSeek 网页版不支持，改用 API 答题")
                do {
                    // Solver.solveFolio aliases again and restores to these page_N ids.
                    let items = try await Solver.solveFolio(snapshot, folio: images, general: general, allowPartial: true)
                    answers += items
                    await observer?.batchFinished(items.count, false)
                } catch {
                    failures.append("含图片的题（\(list)）用 API 求解失败: \(Solver.describe(error))")
                    await observer?.batchFinished(0, true)
                }
            } else {
                logWarn("以下题目含图片，DeepSeek 网页版只发文字题，且 AI 设置里没有可用的 API，已跳过不填：\(list)")
                failures.append("含图片的题（\(list)）已跳过")
            }
        }

        if !failures.isEmpty {
            let message = "成功求解 \(answers.count) 题，失败或跳过 \(failures.count) 处。\(failures.joined(separator: "；"))"
            if !allowPartial || answers.isEmpty {
                throw QuizError(message)
            }
            logWarn(message)
        }
        return QuestionAliases.restore(answers, original: original)
    }

    private struct BatchOutcome {
        var answers: [AnswerItem] = []
        var failure: DeepSeekFailure?
        var error: String?
    }

    /// One batch: prompt text (no images), one web request, answer self-check, at most one re-ask
    /// of the questions that failed it.
    private static func solveBatch(_ batch: Batch, original: [String: String]) async -> BatchOutcome {
        var outcome = BatchOutcome()
        let questions = batch.questions.map { $0.question }
        func list(_ failed: [(id: String, reason: String)]) -> String {
            failed.map { "\(QuestionAliases.describe($0.id, original: original))：\($0.reason)" }.joined(separator: "；")
        }
        let first: Result<[AnswerItem], Error> = await ask(batch)
        var review: AnswerCheck.Review
        switch first {
        case .success(let items):
            review = AnswerCheck.review(items, questions: questions)
        case .failure(let error):
            outcome.failure = error as? DeepSeekFailure
            outcome.error = (error as? DeepSeekFailure)?.logText ?? Solver.describe(error)
            return outcome
        }
        if !review.failed.isEmpty {
            logWarn("答案自查未通过 \(review.failed.count) 题，重新询问一次：\(list(review.failed))")
            let failedIDs = Set(review.failed.map { $0.id })
            var retry = batch
            retry.questions = batch.questions.filter { failedIDs.contains($0.question.data.id) }
            switch await ask(retry) {
            case .success(let items):
                let again = AnswerCheck.review(items, questions: retry.questions.map { $0.question })
                review.answers += again.answers
                review.failed = again.failed
            case .failure(let error):
                logWarn("重新询问失败：\((error as? DeepSeekFailure)?.logText ?? Solver.describe(error))")
                outcome.failure = error as? DeepSeekFailure
            }
            if !review.failed.isEmpty {
                logWarn("以下题目两次自查都未通过，已跳过不填：\(list(review.failed))")
            }
        }
        if review.answers.isEmpty {
            outcome.error = "没有通过自查的答案：\(list(review.failed))"
            return outcome
        }
        let order = Dictionary(uniqueKeysWithValues: questions.enumerated().map { ($1.data.id, $0) })
        outcome.answers = review.answers.sorted { (order[$0.index] ?? 0) < (order[$1.index] ?? 0) }
        return outcome
    }

    private static func ask(_ batch: Batch) async -> Result<[AnswerItem], Error> {
        let text: String
        do {
            let system = try PromptBuilder.instructions(batch)
            let prompt = PromptBuilder.assemble(batch, images: [], system: system)
            let parts: [String] = prompt.parts.compactMap { part in
                if case .text(let value) = part { return value }
                return nil
            }
            text = DeepSeekPromptText.flatten(system: prompt.system, texts: parts)
        } catch {
            return .failure(error)
        }
        switch await DeepSeekWeb.shared.generate(text) {
        case .success(let content):
            do {
                return .success(try PromptBuilder.parseAnswerList(DeepSeekReply.jsonText(content)))
            } catch {
                logWarn("DeepSeek 网页版回答无法解析（\(content.count) 字）")
                return .failure(DeepSeekFailure.badAnswer)
            }
        case .failure(let failure):
            return .failure(failure)
        }
    }
}
