# テストの土台。ok / eq で確かめ、失敗は errors にたまる。各テストは最後に true を返す(途中で止まったことを見分けるため)。
# 写し元: knock-chain の tests/suite.gd(コミット 242bcba)。
extends RefCounted

var errors: Array = []


func ok(cond: bool, msg: String) -> void:
	if not cond:
		errors.append(msg)


func eq(got: Variant, want: Variant, msg: String) -> void:
	if typeof(got) != typeof(want) or got != want:
		errors.append("%s: %s のはずが %s" % [msg, want, got])
