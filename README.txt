Realistic Sheep Production v0.2.3
Derwen Modding

Adds seasonal sheep milk production to sheep husbandries using the base game MILK fill type and Giants' husbandry pallet system.

Main features
- Sheep milk output as a pallet product.
- Milk shares the existing wool pallet spawn area.
- Existing milk pallets are filled before a new pallet is spawned.
- If the pallet area is blocked, pending milk waits until space is available.
- Seasonal sheep milk production.
- Seasonal continuous wool production when no dedicated wool mod is active.

Compatibility
- Realistic Livestock: sheep milk can use individual ewe data, including lactation/recent birth, productivity genetics and disease output modifiers. Wool can use RLRM individual sheep data when no external wool system is active.
- Seasonal Wool Production: when detected, this mod leaves WOOL untouched so the shearing system controls wool output.
- Sheep Pasture Welfare: when detected, pasture condition, welfare, wetness, poaching, stocking pressure and meadow availability apply a conservative output factor to sheep milk and to wool when this mod is controlling wool.

Expected behaviour by mod combination
- Realistic Sheep Production only: seasonal sheep milk + seasonal continuous wool.
- Realistic Sheep Production + Sheep Pasture Welfare: seasonal outputs are affected by pasture condition and welfare pressure.
- Realistic Sheep Production + Realistic Livestock: RLRM-aware sheep milk + RLRM-aware seasonal wool.
- Realistic Sheep Production + Realistic Livestock + Sheep Pasture Welfare: RLRM animal data plus pasture welfare pressure affects sheep milk; wool is affected when this mod controls wool.
- Realistic Sheep Production + Realistic Livestock + Seasonal Wool Production: RLRM-aware sheep milk + wool handled by Seasonal Wool Production.
- Realistic Sheep Production + Realistic Livestock + Sheep Pasture Welfare + Seasonal Wool Production: RLRM-aware sheep milk affected by pasture welfare; wool handled by Seasonal Wool Production.
