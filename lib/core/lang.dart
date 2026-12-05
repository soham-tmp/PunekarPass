enum AppLang {
  en('English', 'English', 'en-IN', 'Hi! I\'m Saathi, your Pune commute assistant. Where would you like to go?'),
  hi('Hindi', 'हिंदी', 'hi-IN', 'नमस्ते! मैं साथी हूँ, आपका पुणे यात्रा सहायक। आप कहाँ जाना चाहते हैं?'),
  mr('Marathi', 'मराठी', 'mr-IN', 'नमस्कार! मी साथी, तुमचा पुणे प्रवास सहाय्यक. तुम्हाला कुठे जायचं आहे?');

  final String english, native, locale, greeting;
  const AppLang(this.english, this.native, this.locale, this.greeting);

  String get speakHint => switch (this) {
        AppLang.en => 'Tap the mic and speak',
        AppLang.hi => 'माइक दबाएँ और बोलें',
        AppLang.mr => 'माइक दाबा आणि बोला',
      };
  String get typeHint => switch (this) {
        AppLang.en => 'Ask anything… e.g. "Balewadi Phata to Panchshil Towers"',
        AppLang.hi => 'कुछ भी पूछें… जैसे "बालेवाडी फाटा से खराडी"',
        AppLang.mr => 'काहीही विचारा… उदा. "बालेवाडी फाट्यावरून खराडीला"',
      };
  String get listening => switch (this) {
        AppLang.en => 'Listening… tap to stop',
        AppLang.hi => 'सुन रहा हूँ… रोकने के लिए दबाएँ',
        AppLang.mr => 'ऐकतोय… थांबवण्यासाठी दाबा',
      };
  String get thinking => switch (this) {
        AppLang.en => 'Planning…',
        AppLang.hi => 'योजना बना रहा हूँ…',
        AppLang.mr => 'नियोजन करतोय…',
      };
  String get howLong => switch (this) {
        AppLang.en => 'How long will you stay there?',
        AppLang.hi => 'आप वहाँ कितनी देर रुकेंगे?',
        AppLang.mr => 'तुम्ही तिथे किती वेळ थांबाल?',
      };
  String get pickShop => switch (this) {
        AppLang.en => 'These are on your route. Pick one:',
        AppLang.hi => 'ये आपके रास्ते में हैं। एक चुनें:',
        AppLang.mr => 'हे तुमच्या मार्गावर आहेत. एक निवडा:',
      };
  String get needTrip => switch (this) {
        AppLang.en => 'First tell me where you are going, then I can find stops on your route.',
        AppLang.hi => 'पहले बताइए कि आप कहाँ जा रहे हैं, फिर मैं रास्ते में दुकानें ढूँढूँगा।',
        AppLang.mr => 'आधी सांगा तुम्ही कुठे जात आहात, मग मी मार्गावरची दुकानं शोधतो.',
      };
  String get aiDown => switch (this) {
        AppLang.en => 'The AI service is busy right now. You can still plan trips from the search box.',
        AppLang.hi => 'AI सेवा अभी व्यस्त है। आप सर्च बॉक्स से यात्रा प्लान कर सकते हैं।',
        AppLang.mr => 'AI सेवा सध्या व्यस्त आहे. तुम्ही सर्च बॉक्समधून प्रवास नियोजन करू शकता.',
      };
  String get notFound => switch (this) {
        AppLang.en => 'I could not find that place in Pune. Could you say it differently?',
        AppLang.hi => 'मुझे पुणे में वह जगह नहीं मिली। क्या आप दूसरे तरीके से बता सकते हैं?',
        AppLang.mr => 'ती जागा पुण्यात सापडली नाही. वेगळ्या शब्दांत सांगाल का?',
      };
  String get translatorTitle => switch (this) {
        AppLang.en => 'Translating to English',
        AppLang.hi => 'हिंदी में अनुवाद',
        AppLang.mr => 'मराठीत भाषांतर',
      };
}
