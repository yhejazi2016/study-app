/// What the student wants made from their material.
class PromptOptions {
  final bool questions, cards, map;
  final int count;
  final Difficulty difficulty;
  const PromptOptions({
    this.questions = true,
    this.cards = true,
    this.map = true,
    this.count = 15,
    this.difficulty = Difficulty.mixed,
  });
}

enum Difficulty {
  easy('سهلة', 'سهلة تقيس التذكر والفهم المباشر'),
  mixed('متنوعة', 'متدرجة من السهل إلى الصعب'),
  hard('صعبة', 'صعبة تقيس التطبيق والتحليل');

  final String label, description;
  const Difficulty(this.label, this.description);
}

/// The instructions the student pastes into any free assistant. With no
/// [material] they attach their file there instead. `readReply` in reply.dart
/// reads what comes back. [firstPage] is where the attached pages start in the
/// student's own file, when only a part of it is attached.
String buildPrompt(PromptOptions o, {String material = '', int? firstPage}) {
  final text = material.trim();
  final shape = [
    '  "title": "عنوان قصير للدرس"',
    if (o.questions) '  "questions": [{"text": "نص السؤال", "options": ["خيار", "خيار", "خيار", "خيار"], "answer": 1, "explanation": "سبب صحة الإجابة في جملة أو جملتين", "page": "12"}]',
    if (o.cards) '  "cards": [{"front": "مصطلح أو سؤال قصير", "back": "التعريف أو الإجابة المختصرة", "page": "12"}]',
    if (o.map) '  "map": {"label": "الموضوع الرئيسي", "children": [{"label": "فكرة رئيسية", "note": "توضيح قصير", "children": [{"label": "فكرة فرعية", "note": ""}]}]}',
  ].join(',\n');
  return [
    'أنت معلّم خبير تساعد طالباً على المذاكرة. '
        '${text.isEmpty ? 'اقرأ المادة المرفقة مع هذه الرسالة كاملة' : 'اقرأ المادة الموجودة في آخر هذه الرسالة كاملة'}، '
        'ثم حوّلها إلى مواد مذاكرة.',
    '',
    'المطلوب:',
    if (o.questions)
      '- ${o.count} سؤال اختيار من متعدد، ${o.difficulty.description}. لكل سؤال 4 خيارات متقاربة وإجابة صحيحة واحدة فقط. answer هو رقم الخيار الصحيح: 1 للأول و4 للرابع. وزّع الإجابات الصحيحة على المواضع الأربعة.',
    if (o.cards) '- ${o.count} بطاقة مراجعة لأهم المصطلحات والقوانين والأفكار.',
    if (o.map)
      '- خريطة ذهنية واحدة: من 3 إلى 7 أفكار رئيسية، وتحتها أفكار فرعية، بحد أقصى 40 فكرة. label من كلمة إلى 6 كلمات.',
    '',
    'القواعد:',
    '- اعتمد على المادة وحدها، ولا تضف معلومة ليست فيها. إذا لم تكفِ المادة لهذا العدد فاكتب عدداً أقل.',
    '- اكتب بلغة المادة نفسها، وبرموزها كما وردت. اكتب المعادلات نصاً عادياً مثل س² دون LaTeX.',
    if (firstPage != null)
      '- page هو ترتيب الصفحة في الملف لا الرقم المطبوع عليها، والعد يبدأ من $firstPage: أول صفحة في الملف المرفق رقمها $firstPage، والتي تليها ${firstPage + 1}، وهكذا.'
    else
      '- page هو رقم الصفحة إن كان ظاهراً في المادة، وإلا فاتركه فارغاً "".',
    '- تأكد من صحة كل إجابة قبل كتابتها.',
    '- أجب بكتلة JSON واحدة فقط داخل ```json، دون أي كلام قبلها أو بعدها، وبهذا الشكل بالضبط:',
    '',
    '{\n$shape\n}',
    '- داخل النصوص استخدم «» بدل علامة الاقتباس ".',
    if (text.isNotEmpty) ...['', 'المادة:', text],
  ].join('\n');
}
