---
name: godot-inventory-economy
description: "Inventory and economy patterns for Godot 4.x: resource-based item definitions, stackable/unique items, drag-drop UI, equip systems, currency management, and save integration. Use when building item systems, shops, or economies in Godot games."
license: MIT
compatibility:
  - godot-4.0
  - godot-4.1
  - godot-4.2
  - godot-4.3
  - godot-4.4
  - godot-4.5
  - godot-4.6
  - godot-4.7
  - godot-4.8
metadata:
  author: vl4dt
  version: 0.1.0
  tags:
    - godot
    - inventory
    - economy
    - items
    - equip
  created: 2026-06-21
---

# Inventory and Economy Systems in Godot

Patterns for item management, equipping, and game economies.

## Resource-Based Item Definitions

Define all items as `Resource` files — no code changes needed for new items:

```gdscript
class_name ItemData extends Resource

enum ItemType { CONSUMABLE, EQUIPMENT, KEY_ITEM, MATERIAL }
enum EquipmentSlot { HEAD, CHEST, HANDS, FEET, WEAPON, ACCESSORY }

@export var item_id: String = ""
@export var display_name: String = ""
@export var description: String = ""
@export var icon: Texture2D = null
@export var item_type: ItemType = ItemType.MATERIAL
@export_range(1, 999) var stack_size: int = 1  # Max per stack, 1 = does not stack
@export var value: int = 0  # Gold/sell value
@export var equipment_slot: EquipmentSlot = EquipmentSlot.WEAPON

# Stat modifiers (for equipment)
@export var stat_modifiers: Dictionary = {}  # {"speed": 10, "defense": 5}

# Consumable effects
@export var heal_amount: int = 0
@export var effect_script: Script = null  # Optional custom effect
```

### Item Instance (Runtime)

```gdscript
class_name InventoryItem extends Resource

@export var item_data: ItemData
@export var quantity: int = 1
@export var durability: float = 1.0  # 0.0 to 1.0, -1 = unbreakable
@export var is_equipped: bool = false
```

## Inventory Manager

Core inventory system with stack management. `items` has a fixed number of slots, and an empty slot is `null`, so items stay where the player put them:

```gdscript
class_name Inventory extends Node

signal item_equipped(item: InventoryItem, slot: ItemData.EquipmentSlot)
signal item_unequipped(slot: ItemData.EquipmentSlot)
signal inventory_changed()

@export var max_slots: int = 20
var items: Array[InventoryItem] = []
var equipped: Dictionary[ItemData.EquipmentSlot, InventoryItem] = {}

func _init() -> void:
    items.resize(max_slots)

func _ready() -> void:
    items.resize(max_slots)  # The exported value is only known now

## Returns how many did not fit. 0 means that everything was added.
func add_item(data: ItemData, quantity: int = 1) -> int:
    # Fill stacks that are already there
    for item in items:
        if quantity > 0 and item and item.item_data == data and item.quantity < data.stack_size:
            var added := mini(quantity, data.stack_size - item.quantity)
            item.quantity += added
            quantity -= added

    # Then use empty slots
    for i in items.size():
        if quantity <= 0:
            break
        if items[i] == null:
            var item := InventoryItem.new()
            item.item_data = data
            item.quantity = mini(quantity, data.stack_size)
            items[i] = item
            quantity -= item.quantity

    inventory_changed.emit()
    return quantity

## How many more of this item fit.
func get_space_for(data: ItemData) -> int:
    var space := 0
    for item in items:
        if item == null:
            space += data.stack_size
        elif item.item_data == data:
            space += data.stack_size - item.quantity
    return space

func remove_item(index: int, quantity: int = 1) -> bool:
    if index < 0 or index >= items.size() or items[index] == null or items[index].quantity < quantity:
        return false

    var item := items[index]
    item.quantity -= quantity
    if item.quantity == 0:
        if item.is_equipped:
            unequip(item.item_data.equipment_slot)
        items[index] = null
    inventory_changed.emit()
    return true

func swap(from: int, to: int) -> void:
    var item := items[from]
    items[from] = items[to]
    items[to] = item
    inventory_changed.emit()

func equip(index: int) -> bool:
    var item := items[index]
    if item == null or item.item_data.item_type != ItemData.ItemType.EQUIPMENT:
        return false

    var slot := item.item_data.equipment_slot
    unequip(slot)
    item.is_equipped = true
    equipped[slot] = item
    item_equipped.emit(item, slot)
    return true

func unequip(slot: ItemData.EquipmentSlot) -> bool:
    if not equipped.has(slot):
        return false
    equipped[slot].is_equipped = false
    equipped.erase(slot)
    item_unequipped.emit(slot)
    return true
```

## Drag-and-Drop Inventory UI

Controls have drag and drop built in: override three methods, and Godot handles mouse, touch and the preview under the cursor.

```gdscript
class_name InventorySlot extends PanelContainer

var inventory: Inventory
var slot_index: int = 0
@onready var icon: TextureRect = $Icon      # Mouse > Filter: Ignore, so that the slot gets the mouse
@onready var amount: Label = $Amount

func update_display() -> void:
    var item := inventory.items[slot_index]
    icon.texture = item.item_data.icon if item else null
    amount.text = str(item.quantity) if item and item.quantity > 1 else ""
    tooltip_text = item.item_data.display_name if item else ""

func _get_drag_data(_at_position: Vector2) -> Variant:
    if inventory.items[slot_index] == null:
        return null
    var preview := TextureRect.new()
    preview.texture = icon.texture
    set_drag_preview(preview)
    return self

func _can_drop_data(_at_position: Vector2, data: Variant) -> bool:
    return data is InventorySlot and data.inventory == inventory

func _drop_data(_at_position: Vector2, data: Variant) -> void:
    inventory.swap(data.slot_index, slot_index)
```

### Inventory Grid

```gdscript
class_name InventoryGrid extends GridContainer

@export var inventory: Inventory
@export var slot_scene: PackedScene

func _ready():
    for i in inventory.max_slots:
        var slot: InventorySlot = slot_scene.instantiate()
        slot.inventory = inventory
        slot.slot_index = i
        add_child(slot)
    inventory.inventory_changed.connect(refresh)
    refresh()

func refresh() -> void:
    for slot: InventorySlot in get_children():
        slot.update_display()
```

### Search Box (Godot 4.8+)

`FuzzySearch` finds items despite typing errors and swapped words:

```gdscript
var _search := FuzzySearch.new()

func find_items(query: String, all: Array[ItemData]) -> Array[ItemData]:
    var names: PackedStringArray = []
    for data in all:
        names.append(tr(data.display_name))
    var found: Array[ItemData] = []
    for result in _search.search_all(query, names):  # Best match first
        found.append(all[result.original_index])
    return found
```

## Currency and Shop System

```gdscript
class_name EconomyManager extends Node

signal gold_changed(amount: int)
signal item_purchased(item: ItemData, cost: int)
signal item_sold(item: ItemData, price: int)

var gold: int = 0

func add_gold(amount: int) -> void:
    gold += amount
    gold_changed.emit(gold)

func spend_gold(amount: int) -> bool:
    if gold < amount:
        return false
    gold -= amount
    gold_changed.emit(gold)
    return true

# Shop transaction
func buy_item(inventory: Inventory, item_data: ItemData, price: int) -> bool:
    # Check both before changing either
    if inventory.get_space_for(item_data) < 1 or not spend_gold(price):
        return false
    inventory.add_item(item_data)
    item_purchased.emit(item_data, price)
    return true

func sell_item(inventory: Inventory, item_index: int, price: int) -> bool:
    var inv_item := inventory.items[item_index]
    if inv_item == null or not inventory.remove_item(item_index, 1):
        return false
    add_gold(price)
    item_sold.emit(inv_item.item_data, price)
    return true
```

## Save Integration

Save ids instead of the item resources, so that balance changes in an update reach old saves. These go into `Inventory`:

```gdscript
func serialize() -> Array:
    var result := []
    for item in items:
        result.append(null if item == null else {
            "item_id": item.item_data.item_id,
            "quantity": item.quantity,
            "durability": item.durability,
            "equipped": item.is_equipped,
        })
    return result

func deserialize(data: Array) -> void:
    items.fill(null)
    equipped.clear()
    for i in mini(data.size(), items.size()):
        if data[i] == null:
            continue
        var path := "res://items/%s.tres" % data[i].item_id
        if not ResourceLoader.exists(path):
            push_warning("Item no longer exists: %s" % data[i].item_id)
            continue
        var item := InventoryItem.new()
        item.item_data = load(path)
        item.quantity = int(data[i].quantity)  # JSON turns every number into a float
        item.durability = data[i].get("durability", 1.0)
        items[i] = item
        if data[i].get("equipped", false):
            equip(i)
    inventory_changed.emit()
```

## Tips

- Item resources are loaded once and shared. Everything that differs between two copies of an item belongs in `InventoryItem`, never in `ItemData`.
- In multiplayer, only the server may change gold and items. Clients ask for it.
- Count up a gold label with `create_tween().tween_method(...)`.

## MCP Bridge Tools (Optional — Live Editor Integration)

When the MCP bridge is running (Phase 2), these tools can inspect and modify your project live:

- **`script_read`** / **`script_edit`** — Read and modify inventory scripts
- **`scene_tree`** — Inspect inventory UI node hierarchy

> **Note:** MCP tools require the Godot editor to be running with the MCP plugin enabled. Skills work independently without the bridge.

## References

- [Resources](https://docs.godotengine.org/en/stable/tutorials/scripting/resources.html)
- [Saving games](https://docs.godotengine.org/en/stable/tutorials/io/saving_games.html)
- [Custom GUI controls](https://docs.godotengine.org/en/stable/tutorials/ui/custom_gui_controls.html)
- [Control: drag and drop methods](https://docs.godotengine.org/en/stable/classes/class_control.html)
