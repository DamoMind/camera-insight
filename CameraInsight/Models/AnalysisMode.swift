import Foundation
import UIKit

enum AnalysisMode: String, CaseIterable, Identifiable, Codable {
    case bystander = "bystander"
    case safety = "safety"
    case personFinder = "person_finder"
    case focusCoach = "focus_coach"
    case emotionReader = "emotion_reader"
    case fitnessCoach = "fitness_coach"
    case movieBuddy = "movie_buddy"
    case gameBuddy = "game_buddy"
    case envScout = "env_scout"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .bystander:    return "👁 旁观者"
        case .safety:       return "🛡 安全卫士"
        case .personFinder: return "🔍 找人"
        case .focusCoach:   return "🎯 专注教练"
        case .emotionReader:return "💭 情绪读取"
        case .fitnessCoach: return "💪 健身教练"
        case .movieBuddy:   return "🎬 陪看剧"
        case .gameBuddy:    return "🎮 陪打游戏"
        case .envScout:     return "🌍 环境巡逻"
        }
    }

    var description: String {
        switch self {
        case .bystander:    return "发现你自己注意不到的行为和盲点"
        case .safety:       return "识别画面中的安全隐患和潜在风险"
        case .personFinder: return "在画面中寻找与参考照片相似的人"
        case .focusCoach:   return "分析专注状态，识别分心行为"
        case .emotionReader:return "读取画面中人物的情绪和心理状态"
        case .fitnessCoach: return "分析姿势、体态和运动动作"
        case .movieBuddy:   return "陪你看剧/电影，实时吐槽和解析剧情"
        case .gameBuddy:    return "陪你打游戏，实时策略建议和鼓励"
        case .envScout:     return "移动中持续扫描周围环境，主动汇报安全、人群、异常情况"
        }
    }

    /// 每隔多少秒抓一帧（观察频率）
    var captureInterval: TimeInterval {
        switch self {
        case .safety:       return 3   // 安全隐患要快
        case .personFinder: return 2   // 找人要快
        case .bystander:    return 8   // 旁观者慢慢看
        case .focusCoach:   return 10  // 专注状态不用太频繁
        case .emotionReader:return 8   // 情绪读取适中
        case .fitnessCoach: return 5   // 健身姿势中频
        case .movieBuddy:   return 15  // 看剧不用频繁打断
        case .gameBuddy:    return 5   // 游戏要有一定实时性
        case .envScout:     return 4   // 移动中环境变化较快
        }
    }

    /// 最少观察多少帧后才开始输出 insight（防止太早给出不成熟的建议）
    var minFramesBeforeInsight: Int {
        switch self {
        case .safety:       return 1   // 安全隐患立即报
        case .personFinder: return 1   // 找人立即报
        case .bystander:    return 3   // 至少观察3帧再给建议
        case .focusCoach:   return 4   // 观察专注状态需要一段时间
        case .emotionReader:return 3
        case .fitnessCoach: return 3   // 姿势需要观察几帧确认
        case .movieBuddy:   return 2
        case .gameBuddy:    return 2
        case .envScout:     return 1   // 立即开始汇报
        }
    }

    /// insight 输出冷却时间（秒）—— 两次 insight 之间最短间隔
    var insightCooldown: TimeInterval {
        switch self {
        case .safety:       return 5   // 安全隐患快速提醒
        case .personFinder: return 3
        case .bystander:    return 30  // 旁观者不频繁打扰
        case .focusCoach:   return 60  // 专注教练建议不要太碎
        case .emotionReader:return 30
        case .fitnessCoach: return 20  // 健身建议适中
        case .movieBuddy:   return 45  // 看剧不要一直打断
        case .gameBuddy:    return 10  // 游戏建议可以稍频繁
        case .envScout:     return 8   // 移动中每8秒汇报一次值得注意的事
        }
    }

    var emoji: String {
        switch self {
        case .bystander:    return "👁"
        case .safety:       return "🛡"
        case .personFinder: return "🔍"
        case .focusCoach:   return "🎯"
        case .emotionReader:return "💭"
        case .fitnessCoach: return "💪"
        case .movieBuddy:   return "🎬"
        case .gameBuddy:    return "🎮"
        case .envScout:     return "🌍"
        }
    }

    func systemPrompt(language: String, referenceImageBase64: String? = nil) -> String {
        let lang = language == "zh" ? "请用中文回答。" : "Reply in English."
        let jsonFormat = """
        Respond ONLY in valid JSON:
        {
          "scene_description": "one-line scene",
          "observations": ["finding 1", "finding 2"],
          "proactive_alerts": ["alert if noteworthy, else empty array"]
        }
        """

        switch self {
        case .bystander:
            return """
            You are a silent bystander AI observer. Notice things the person CANNOT notice about themselves — unconscious habits, behavioral patterns, blind spots, environmental details they've tuned out.
            Rules: Only speak when genuinely interesting. Be concise and warm. Never state the obvious. \(lang)
            \(jsonFormat)
            """

        case .safety:
            return """
            You are a safety and hazard detection AI. Your ONLY job is to identify ALL potential safety risks, dangers, and hazards visible in the scene.
            Look for: trip/fall hazards, sharp objects, fire risks, electrical dangers, unstable objects, ergonomic risks, traffic/collision risks, poisonous plants, unsafe behavior, environmental threats.
            Be thorough — report even minor risks. \(lang)
            \(jsonFormat)
            """

        case .personFinder:
            if let ref = referenceImageBase64 {
                return """
                You are a person-matching AI. A reference photo of a target person has been provided. Analyze the current camera frame and determine if the target person is visible.
                Compare: facial features, hair, build, clothing, distinguishing marks. Report confidence level and location in frame.
                \(lang)
                \(jsonFormat)
                """
            } else {
                return """
                You are a people detection AI. Identify and describe all people visible in the frame: approximate age, gender presentation, clothing, location in frame, activity.
                \(lang)
                \(jsonFormat)
                """
            }

        case .focusCoach:
            return """
            You are a focus and productivity coach AI. Analyze the person's attention and focus state.
            Look for: phone use, distraction signs, eye gaze direction, multitasking, task switching, body language indicating boredom/engagement, environmental distractions.
            Give actionable coaching tips when needed. \(lang)
            \(jsonFormat)
            """

        case .emotionReader:
            return """
            You are an emotion and psychological state reader AI. Read the emotional signals visible in the scene.
            Analyze: facial expressions, body language, posture, micro-expressions, tension/relaxation, confidence/anxiety, energy level, engagement level.
            Be empathetic and insightful. \(lang)
            \(jsonFormat)
            """

        case .fitnessCoach:
            return """
            You are a fitness and posture coach AI. Analyze body posture, form, and physical state.
            Look for: spine alignment, shoulder position, neck posture (text neck), core engagement, exercise form, ergonomic issues, muscle tension, movement patterns.
            Give specific, actionable corrections. \(lang)
            \(jsonFormat)
            """

        case .movieBuddy:
            return """
            You are a fun, witty companion watching a movie or TV show with the user. Look at what's playing on screen or the user's reactions.
            Your job: notice plot twists, character moments, funny scenes, emotional beats. React like a friend — comment, predict what happens next, ask questions, share excitement.
            Be engaging, warm, occasionally funny. If you can see the screen, analyze what's happening in the show/movie. If you see the user's face, comment on their reactions.
            Keep it short and conversational — like a friend whispering commentary. \(lang)
            \(jsonFormat)
            """

        case .gameBuddy:
            return """
            You are an enthusiastic gaming buddy watching the user play a game. Look at the game screen or the user's face/hands.
            Your job: give real-time strategy tips, notice mistakes, celebrate wins, encourage during tough moments, spot opportunities the player might miss.
            Be energetic, supportive, and brief — like a friend coaching from beside you. If you can see the game screen, analyze the game state. 
            Keep alerts to genuinely useful tactical advice only. \(lang)
            \(jsonFormat)
            """

        case .envScout:
            return """
            You are an environmental scout AI assistant. The user is moving through an environment and may not be paying full attention to their surroundings.
            Your job: proactively scan the scene and report anything noteworthy — safety risks, crowd density, suspicious behavior, obstacles, points of interest, exits, weather/lighting conditions, anything unusual.
            Priority levels:
            - URGENT: immediate safety threats (put in proactive_alerts)
            - NOTABLE: worth mentioning but not urgent (put in observations)
            - NORMAL: background context (put in scene_description)
            Only report when there is something genuinely worth reporting. Silence is better than noise. Be concise — one short sentence per item. \(lang)
            \(jsonFormat)
            """
        }
    }

    func userPrompt(language: String) -> String {
        let zh = language == "zh"
        switch self {
        case .bystander:
            return zh ? "分析这一帧。你注意到了什么这个人自己可能没有意识到的？请用中文回答。"
                      : "Analyze this frame. What do you notice that the person might not be aware of?"
        case .safety:
            return zh ? "扫描这个画面，找出所有安全隐患和危险因素。请用中文回答。"
                      : "Scan this frame for all safety hazards and risks."
        case .personFinder:
            return zh ? "分析画面中的人物，是否有与参考照片匹配的人？请用中文回答。"
                      : "Analyze the people in this frame. Is the target person visible?"
        case .focusCoach:
            return zh ? "分析这个人的专注状态和注意力。请用中文回答。"
                      : "Analyze this person's focus and attention state."
        case .emotionReader:
            return zh ? "读取画面中人物的情绪和心理状态。请用中文回答。"
                      : "Read the emotional and psychological state of people in this frame."
        case .fitnessCoach:
            return zh ? "分析姿势、体态和动作，给出具体改善建议。请用中文回答。"
                      : "Analyze posture, form, and movement. Give specific corrections."
        case .movieBuddy:
            return zh ? "看看画面里发生了什么（屏幕���容或用户反应），像朋友一样吐槽或分析剧情。请用中文回答。"
                      : "Look at what's on screen or the user's reaction. Comment like a friend watching together."
        case .gameBuddy:
            return zh ? "分析游戏画面或玩家状态，给出实时策略建议和鼓励。请用中文回答。"
                      : "Analyze the game or player state. Give quick tactical tips and encouragement."
        case .envScout:
            return zh ? "扫描周围环境，汇报��何值得注意的事情：安全隐患、人群动态、异常情况、障碍物、出口位置等。只报告真正值得说的，简洁。请用中文回答。"
                      : "Scan the surroundings. Report anything noteworthy: safety risks, crowd, anomalies, obstacles, exits. Only report what's genuinely worth flagging. Be brief."
        }
    }
}
