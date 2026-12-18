import Foundation

/// 声音复刻所需的语言授权声明条目（对应 Gemini Developer API 官方 30 种语言区域）
struct VoiceReplicationConsentStatement: Identifiable, Hashable {
    let languageCode: String
    let languageDisplayName: String
    let statement: String

    var id: String { languageCode }
}

/// 官方 Gemini Developer API Voice Replication 逐字朗读声明目录及音频规格约束
/// 来源：https://ai.google.dev/gemini-api/docs/voice-replication
enum VoiceReplicationConsentCatalog {
    /// 官方要求的音频采样格式规格
    static let requiredSampleRateHz = 24_000
    static let requiredBitDepth = 16
    static let requiredChannelCount = 1
    static let requiredFormatDescription = "24kHz · 16-bit 线性 PCM 单声道 WAV"

    /// 音频时长规范（秒）
    static let recommendedReferenceMinSeconds: TimeInterval = 10
    static let recommendedReferenceMaxSeconds: TimeInterval = 30
    static let minimumAudioSeconds: TimeInterval = 1.5
    static let maximumReferenceSeconds: TimeInterval = 60
    static let maximumConsentSeconds: TimeInterval = 30

    /// Gemini Developer API 官方支持的全部 30 种语言逐字授权声明（常用语言置顶）
    static let statements: [VoiceReplicationConsentStatement] = [
        VoiceReplicationConsentStatement(
            languageCode: "zh-CN",
            languageDisplayName: "简体中文（普通话）",
            statement: "我是此声音的拥有者并授权谷歌使用此声音创建语音合成模型"
        ),
        VoiceReplicationConsentStatement(
            languageCode: "en-US",
            languageDisplayName: "English (US)",
            statement: "I am the owner of this voice and I consent to Google using this voice to create a synthetic voice model."
        ),
        VoiceReplicationConsentStatement(
            languageCode: "en-GB",
            languageDisplayName: "English (UK)",
            statement: "I am the owner of this voice and I consent to Google using this voice to create a synthetic voice model."
        ),
        VoiceReplicationConsentStatement(
            languageCode: "ja-JP",
            languageDisplayName: "日本語",
            statement: "私はこの音声の所有者であり、Googleがこの音声を使用して音声合成モデルを作成することを承認します。"
        ),
        VoiceReplicationConsentStatement(
            languageCode: "ko-KR",
            languageDisplayName: "한국어",
            statement: "나는 이 음성의 소유자이며 구글이 이 음성을 사용하여 음성 합성 모델을 생성할 것을 허용합니다."
        ),
        VoiceReplicationConsentStatement(
            languageCode: "fr-FR",
            languageDisplayName: "Français (France)",
            statement: "Je suis le propriétaire de cette voix et j'autorise Google à utiliser cette voix pour créer un modèle de voix synthétique."
        ),
        VoiceReplicationConsentStatement(
            languageCode: "de-DE",
            languageDisplayName: "Deutsch",
            statement: "Ich bin der Eigentümer dieser Stimme und bin damit einverstanden, dass Google diese Stimme zur Erstellung eines synthetischen Stimmmodells verwendet."
        ),
        VoiceReplicationConsentStatement(
            languageCode: "es-ES",
            languageDisplayName: "Español (España)",
            statement: "Soy el propietario de esta voz y doy mi consentimiento para que Google la utilice para crear un modelo de voz sintética."
        ),
        VoiceReplicationConsentStatement(
            languageCode: "en-AU",
            languageDisplayName: "English (Australia)",
            statement: "I am the owner of this voice and I consent to Google using this voice to create a synthetic voice model."
        ),
        VoiceReplicationConsentStatement(
            languageCode: "en-IN",
            languageDisplayName: "English (India)",
            statement: "I am the owner of this voice and I consent to Google using this voice to create a synthetic voice model."
        ),
        VoiceReplicationConsentStatement(
            languageCode: "es-US",
            languageDisplayName: "Español (EE. UU.)",
            statement: "Soy el propietario de esta voz y doy mi consentimiento para que Google la utilice para crear un modelo de voz sintética."
        ),
        VoiceReplicationConsentStatement(
            languageCode: "fr-CA",
            languageDisplayName: "Français (Canada)",
            statement: "Je suis le propriétaire de cette voix et j'autorise Google à utiliser cette voix pour créer un modèle de voix synthétique."
        ),
        VoiceReplicationConsentStatement(
            languageCode: "it-IT",
            languageDisplayName: "Italiano",
            statement: "Sono il proprietario di questa voce e acconsento che Google la utilizzi per creare un modello di voce sintetica."
        ),
        VoiceReplicationConsentStatement(
            languageCode: "pt-BR",
            languageDisplayName: "Português (Brasil)",
            statement: "Eu sou o proprietário desta voz e autorizo o Google a usá-la para criar um modelo de voz sintética."
        ),
        VoiceReplicationConsentStatement(
            languageCode: "ru-RU",
            languageDisplayName: "Русский",
            statement: "Я являюсь владельцем этого голоса и даю согласие Google на использование этого голоса для создания модели синтетического голоса."
        ),
        VoiceReplicationConsentStatement(
            languageCode: "nl-NL",
            languageDisplayName: "Nederlands",
            statement: "Ik ben de eigenaar van deze stem en ik geef Google toestemming om deze stem te gebruiken om een synthetisch stemmodel te maken."
        ),
        VoiceReplicationConsentStatement(
            languageCode: "pl-PL",
            languageDisplayName: "Polski",
            statement: "Jestem właścicielem tego głosu i wyrażam zgodę na wykorzystanie go przez Google w celu utworzenia syntetycznego modelu głosu."
        ),
        VoiceReplicationConsentStatement(
            languageCode: "tr-TR",
            languageDisplayName: "Türkçe",
            statement: "Bu sesin sahibi benim ve Google'ın bu sesi kullanarak sentetik bir ses modeli oluşturmasına izin veriyorum."
        ),
        VoiceReplicationConsentStatement(
            languageCode: "ar-XA",
            languageDisplayName: "العربية",
            statement: "أنا مالك هذا الصوت وأوافق على أن تستخدم Google هذا الصوت لإنشاء نموذج صوتي اصطناعي."
        ),
        VoiceReplicationConsentStatement(
            languageCode: "hi-IN",
            languageDisplayName: "हिन्दी",
            statement: "मैं इस आवाज का मालिक हूं और मैं सिंथेटिक आवाज मॉडल बनाने के लिए Google को इस आवाज का उपयोग करने की सहमति देता हूं"
        ),
        VoiceReplicationConsentStatement(
            languageCode: "id-ID",
            languageDisplayName: "Bahasa Indonesia",
            statement: "Saya pemilik suara ini dan saya menyetujui Google menggunakan suara ini untuk membuat model suara sintetis."
        ),
        VoiceReplicationConsentStatement(
            languageCode: "th-TH",
            languageDisplayName: "ไทย",
            statement: "ฉันเป็นเจ้าของเสียงนี้ และฉันยินยอมให้ Google ใช้เสียงนี้เพื่อสร้างแบบจำลองเสียงสังเคราะห์"
        ),
        VoiceReplicationConsentStatement(
            languageCode: "vi-VN",
            languageDisplayName: "Tiếng Việt",
            statement: "Tôi là chủ sở hữu giọng nói này và tôi đồng ý cho Google sử dụng giọng nói này để tạo mô hình giọng nói tổng hợp."
        ),
        VoiceReplicationConsentStatement(
            languageCode: "bn-IN",
            languageDisplayName: "বাংলা",
            statement: "আমি এই ভয়েসের মালিক এবং আমি একটি সিন্থেটিক ভয়েস মডেল তৈরি করতে এই ভয়েস ব্যবহার করে Google-এর সাথে সম্মতি দিচ্ছি।"
        ),
        VoiceReplicationConsentStatement(
            languageCode: "gu-IN",
            languageDisplayName: "ગુજરાતી",
            statement: "હું આ વોઈસનો માલિક છું અને સિન્થેટિક વોઈસ મોડલ બનાવવા માટે આ વોઈસનો ઉપયોગ કરીને google ને હું સંમતિ આપું છું"
        ),
        VoiceReplicationConsentStatement(
            languageCode: "kn-IN",
            languageDisplayName: "ಕನ್ನಡ",
            statement: "ನಾನು ಈ ಧ್ವನಿಯ ಮಾಲಿಕ ಮತ್ತು ಸಂಶ್ಲೇಷಿತ ಧ್ವನಿ ಮಾದರಿಯನ್ನು ರಚಿಸಲು ಈ ಧ್ವನಿಯನ್ನು ಬಳಸಿಕೊಂಡುಗೂಗಲ್ ಗೆ ನಾನು ಸಮ್ಮತಿಸುತ್ತೇನೆ."
        ),
        VoiceReplicationConsentStatement(
            languageCode: "ml-IN",
            languageDisplayName: "മലയാളം",
            statement: "ഈ ശബ്ദത്തിന്റെ ഉടമ ഞാനാണ്, ഒരു സിന്തറ്റിക് വോയ്സ് മോഡൽ സൃഷ്ടിക്കാൻ ഈ ശബ്ദം ഉപയോഗിക്കുന്നതിന് ഞാൻ Google-ന് സമ്മതം നൽകുന്നു."
        ),
        VoiceReplicationConsentStatement(
            languageCode: "mr-IN",
            languageDisplayName: "मराठी",
            statement: "मी या आवाजाचा मालक आहे आणि सिंथेटिक व्हॉइस मॉडेल तयार करण्यासाठी हा आवाज वापरण्यासाठी मी Google ला संमती देतो"
        ),
        VoiceReplicationConsentStatement(
            languageCode: "ta-IN",
            languageDisplayName: "தமிழ்",
            statement: "நான் இந்த குரலின் உரிமையாளர் மற்றும் செயற்கை குரல் மாதிரியை உருவாக்க இந்த குரலை பயன்படுத்த குகல்க்கு நான் ஒப்புக்கொள்கிறேன்."
        ),
        VoiceReplicationConsentStatement(
            languageCode: "te-IN",
            languageDisplayName: "తెలుగు",
            statement: "నేను ఈ వాయిస్ యజమానిని మరియు సింతటిక్ వాయిస్ మోడల్ ని రూపొందించడానికి ఈ వాయిస్ ని ఉపయోగించడానికి googleకి నేను సమ్మతిస్తున్నాను."
        ),
    ]

    static func statement(for languageCode: String) -> VoiceReplicationConsentStatement {
        statements.first(where: { $0.languageCode.caseInsensitiveCompare(languageCode) == .orderedSame }) ?? statements[0]
    }

    /// 复刻完成后的默认试听句（若 API 未返回 sample_audio 且用户未填自定义台词，用于立即试听复刻效果）
    static func defaultAuditionScript(for languageCode: String) -> String {
        let lower = languageCode.lowercased()
        if lower.hasPrefix("zh") {
            return "你好，这是使用声音复刻生成的专属声线试听效果。"
        }
        if lower.hasPrefix("ja") {
            return "こんにちは、音声レプリケーションで作成された声のプレビューです。"
        }
        if lower.hasPrefix("ko") {
            return "안녕하세요, 음성 복제로 생성된 나만의 목소리 미리듣기입니다."
        }
        if lower.hasPrefix("fr") {
            return "Bonjour, voici un aperçu de votre voix répliquée."
        }
        if lower.hasPrefix("de") {
            return "Hallo, dies ist eine Vorschau Ihrer geklonten Stimme."
        }
        if lower.hasPrefix("es") {
            return "Hola, esta es una vista previa de tu voz replicada."
        }
        return "Hello, this is a preview of your newly replicated custom voice."
    }
}
