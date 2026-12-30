import Foundation

/// Buttons in other languages. Only what must never be pressed without a yes: paying, deleting and sending. Everything else is an ordinary button.
enum Foreign {
    private static func rx(_ p: String) -> NSRegularExpression { try! NSRegularExpression(pattern: p, options: [.caseInsensitive]) }
    /// Without accents, so that "Endgültig" and "ENDGULTIG" are the same. Scripts whose marks change the letter are matched as they are.
    static func plain(_ s: String) -> String { s.lowercased().replacingOccurrences(of: "ı", with: "i").replacingOccurrences(of: "ł", with: "l").replacingOccurrences(of: "ß", with: "ss").replacingOccurrences(of: "ø", with: "o").folding(options: [.diacriticInsensitive, .widthInsensitive], locale: Locale(identifier: "en")) }
    private static let pay = [
        #"\b(?:(?:ver)?kaufen|kauf abschliessen|bestellen|zahlungspflichtig|kostenpflichtig|(?:be)?zahlen|zur kasse|uberweisen|spenden)\b"#,
        #"\b(?:acheter|payer|passer (?:la |ma )?commande|finaliser (?:la |ma |l'? ?|mon )?(?:commande|achat)|regler (?:la|ma|mon|votre)|faire un don|s'abonner pour)\b|^commander(?: maintenant)?$"#,
        #"\b(?:comprar|pagar|(?:realizar|hacer|tramitar|finalizar|fazer|concluir) (?:el |la |a |o )?(?:pedido|pago|compra|pagamento)|donar|doar)\b"#,
        #"\b(?:acquista(?:re)?|compra(?:re)?(?: ora| adesso| subito)?|paga(?:re)?|ordina (?:ora|adesso|subito)|procedi all'? ?ordine|effettua (?:l'? ?|il )?(?:ordine|pagamento))\b"#,
        #"\b(?:koop|kopen|betaal|betalen|bestel(?:len)?|bestelling plaatsen|afrekenen|doneer|doneren)\b"#,
        #"\b(?:kup|kupuje|kup teraz|zaplac|zamow|zamawiam)\b|\b(?:satin al|hemen al|odeme yap|siparis(?:i)? (?:ver|tamamla|onayla))\b"#,
        #"\b(?:betala|bestall|bestil|beli|bayar|pesan sekarang|mua ngay|thanh toan|dat hang|cumpara|plateste|koupit|zaplatit|objednat|vasarlas|megveszem|fizetes)\b|^mua$|^osta$"#,
    ].map(rx), payRaw = [
        #"\böde\b|\b(?:köp|køb|kjøp)\b"#, #"купить|оплатить|заказать|оформить заказ|пожертвовать|придбати|сплатити|замовити|αγορα|πληρωμη|παραγγελια"#, #"קנה|קני[יה]|לתשלום|שלם|לרכישה"#,
        #"شراء|اشتر(?!ا?ك)|ادفع|الدفع|دفع|اطلب|(?:تاكيد|اتمام) الطلب|تبرع|خرید|پرداخت|ادائیگی"#, #"खरीद|ख़रीद|भुगतान|ซื้อ|ชำระ"#,
        #"(?:购买|購買|支付|付款|结算|結算|结账|結帳|結賬|下单|下單|提交订单|提交訂單|充值|捐款|購入|注文|支払|決済|レジに進む|寄付|구매|구입|결제|주문|지불)(?!履歴|记录|記錄|紀錄|历史|歷史|내역)"#,
    ].map(rx)
    private static let drop = [
        #"\b(?:loschen|entfernen|papierkorb (?:ent)?leeren|supprimer|effacer|vider la corbeille|eliminar|borrar|vaciar (?:la )?papelera|excluir|apagar|esvaziar (?:a )?lixeira|elimina(?:re)?|cancella(?:re)?|svuota (?:il )?cestino|verwijder(?:en)?|usun|skasuj|sil|kaldir|ta bort|radera|slet|slett|poista|hapus|sterge|smazat|odstranit|torles)\b"#,
        #"удалить|стереть|очистить корзину|видалити|διαγραφη|מחק|מחיקה|הסר|حذف|امسح|مسح(?! ضو)|ازالة|افراغ|डिलीट|हटा|ลบ|\bxóa\b"#, #"删除|刪除|移除|清空|削除|消去|ごみ箱を空|삭제|제거|비우기"#,
    ].map(rx)
    /// Said with a delete, or of a whole account: it doesn't come back.
    private static let ever = [
        #"\b(?:endgultig|unwiderruflich|dauerhaft|definitiv\w*|permanente?(?:mente)?|para siempre|para sempre|per sempre|voorgoed|permanent|trwale|nieodwracalnie|kalici\w*|selamanya|papierkorb|corbeille|papelera|lixeira|cestino|kont[oa]|compte|cuenta|conta|account|hesab\w*|alles?|tout|todo|tudo|tutto|wszystko|hepsini)\b"#,
        #"навсегда|безвозвратно|корзину|аккаунт|все|назавжди|לצמיתות|חשבון|نهائي|للابد|الحساب|الكل|سلة|永久|彻底|徹底|完全|账号|帐户|帳戶|全部|清空|アカウント|すべて|ごみ箱|영구|계정|모두|휴지통"#,
    ].map(rx)
    private static let send = [#"\b(?:senden|absenden|envoyer|enviar|invia(?:re)?|verzenden|verstuur|wyslij|gonder|skicka|kirim|publier|publicar|veroffentlichen)\b"#, #"отправить|опубликовать|надіслати|שלח|ارسال|إرسال|نشر"#, #"发送|發送|发布|送信|投稿|보내기|전송|게시"#].map(rx)
    /// "Nicht kaufen", "Abbrechen", "不删除": saying no is always fine.
    private static let no = rx(#"^(?:nicht|nein|ne pas|non|no|nao|niet|nee|nie|не|нет|لا|不|别)[\s,]|^不|しない$|안 함$"#), stop = rx(#"^(?:abbrechen|schliessen|annuler|fermer|cancelar|cerrar|fechar|annulla|chiudi|annuleren|sluiten|anuluj|zamknij|iptal|kapat|vazgec|avbryt|annuller|batal|отмена|закрыть|скасувати|ακυρο|ביטול|סגור|الغاء|اغلاق|取消|关闭|關閉|キャンセル|閉じる|취소|닫기)$"#)
    static func shuts(_ s: String) -> Bool { let p = plain(s).trimmingCharacters(in: .whitespaces); return stop.hits(p) || stop.hits(s) }
    static func acts(_ s: String) -> Set<Act> {
        let p = plain(s), l = s.lowercased(); if no.hits(p) || shuts(s) { return [] }
        func any(_ r: [NSRegularExpression]) -> Bool { r.contains { $0.hits(p) || $0.hits(l) } }
        var k: Set<Act> = []
        if any(pay) || any(payRaw) { k.insert(.money) }
        if any(drop) { k.insert(.trash); if any(ever) { k.insert(.erase) } }
        if any(send) { k.insert(.send) }
        return k
    }
    /// Written in letters eve has no words for. What such a button does has to be said in English first.
    static func strange(_ s: String) -> Bool { s.unicodeScalars.contains { $0.properties.isAlphabetic && $0.value > 0x24F && !(0x1E00...0x1EFF).contains($0.value) && !(0x2C60...0x2C7F).contains($0.value) && !(0x2100...0x218F).contains($0.value) } }
}
