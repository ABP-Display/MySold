final _drafts = <String, String>{};
String? readDraft(String name) => _drafts[name];
void writeDraft(String name, String? value) {
  if (value == null) {
    _drafts.remove(name);
  } else {
    _drafts[name] = value;
  }
}
