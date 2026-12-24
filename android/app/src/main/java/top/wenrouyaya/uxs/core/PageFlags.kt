package top.wenrouyaya.uxs.core

/**
 * Android 1.0 (5): page-side switches that reach a course / exam page without changing the web layer.
 * Course script logs `[uxs:flags?]`; AccountSession writes `window.__uxsFlags` back.
 */
object PageFlags {
    fun script(answerOtherTasks: Boolean, autoSubmitExam: Boolean, promptOnDetectedQuestions: Boolean): String =
        "window.__uxsFlags = { answerOtherTasks: $answerOtherTasks, autoSubmitExam: $autoSubmitExam, promptOnDetectedQuestions: $promptOnDetectedQuestions };undefined;"
}
