# 面の評価(仕様書 §9.10・FR-17)。S: 宝石を全部 かつ par_seconds 以内 / A: 宝石を半分以上 / B: 出口に着いた。
# C は出さない(仕様書に条件が無い。2026-12-09 に S・A・B の 3 段で決まった)。時間は tick を秒にした物で、倒れて戻った時間も含む。
extends RefCounted


static func grade(gems: int, gems_total: int, seconds: float, par_seconds: float) -> String:
	if gems >= gems_total and seconds <= par_seconds:
		return "S"
	if gems * 2 >= gems_total:
		return "A"
	return "B"
