-- Same integer policy and CSV as examples/coupon-checkout.brc.
return function(total)
    if total < 0 then return -1 end
    local discount = 0
    if total >= 30000 then
        discount = total // 10
        if discount > 10000 then discount = 10000 end
    end
    local subtotal = total - discount
    if subtotal < 30000 then return subtotal + 3000 end
    return subtotal
end
