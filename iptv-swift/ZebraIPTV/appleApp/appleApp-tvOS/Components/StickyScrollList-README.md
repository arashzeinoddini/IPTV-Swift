# StickyScrollList - Reusable Component

## Setup Required

**IMPORTANT:** You need to add `StickyScrollList.swift` to your Xcode project:

1. Open Xcode
2. Right-click on `appleApp-tvOS/Components` folder
3. Select "Add Files to appleApp..."
4. Select `StickyScrollList.swift`
5. Make sure "appleApp-tvOS" target is checked
6. Click "Add"

## Usage

The `StickyScrollList` is a generic, reusable component that provides smart sticky header/footer behavior for any scrollable list.

### Basic Example

```swift
import SwiftUI
import Shared

struct MyListView: View {
    @State private var items: [MyItem] = []
    @State private var selectedItem: MyItem?
    @FocusState private var focusedItemID: String?

    var body: some View {
        StickyScrollList(
            items: items,
            selectedItem: $selectedItem,
            focusedItemID: $focusedItemID,
            onItemSelected: { item in
                selectedItem = item
            },
            itemView: { item, isSelected, isFocused in
                MyCustomItemView(
                    item: item,
                    isSelected: isSelected,
                    isFocused: isFocused
                )
            }
        )
    }
}
```

### Customization Options

```swift
StickyScrollList(
    items: myItems,
    selectedItem: $selectedItem,
    focusedItemID: $focusedItemID,
    onItemSelected: onSelect,
    itemView: { item, isSelected, isFocused in
        // Your custom view
    },
    itemSpacing: 16,           // Space between items (default: 12)
    horizontalPadding: 8,      // Horizontal padding (default: 4)
    stickyThreshold: 30,       // Trigger distance (default: 20)
    autoFocusFirst: true       // Auto-focus first item (default: true)
)
```

### Requirements

Your item type must:
1. Conform to `Identifiable`
2. Have an `ID` that conforms to `Hashable`

Example:
```swift
struct MyItem: Identifiable {
    let id: String  // or Int64, UUID, etc.
    let name: String
    // ...
}
```

### Features

- ✅ Smart sticky header (appears when scrolling down)
- ✅ Smart sticky footer (appears when scrolling up)
- ✅ Auto-focus first item on appear
- ✅ Customizable spacing and padding
- ✅ Debug logging for troubleshooting
- ✅ Smooth animations
- ✅ Generic - works with any data type
- ✅ Custom view builder for complete control

## Current Usage

The `LiveTVCategoryList` has been refactored to use this component. See that file for a complete working example.
