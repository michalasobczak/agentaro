# SPEC 011: messages rendered as pinnable blocks, and the pins panel.
module PinsHelper
  # The body of a message: finished messages as blocks with a pin button each.
  def message_body(message)
    assistant = MessageBlocks.markdown?(message)
    return(assistant ? markdown(message.content) : message.content) unless message.pinnable?

    pinned = message.pins.index_by(&:block_index)
    blocks = MessageBlocks.for_message(message).each_with_index.map do |block, i|
      pin = pinned[i]
      tag.div(class: ["msg-block", ("pinned" if pin)], data: { block_index: i, pin_id: pin&.id }) do
        safe_join([assistant ? markdown(block) : block, pin_button(pin)])
      end
    end
    safe_join(blocks)
  end

  def pin_button(pin)
    tag.button("📌", type: "button", class: "pin-btn", data: { action: "pins#toggle" },
                     title: pin ? "Unpin" : "Pin this paragraph", "aria-label": pin ? "Unpin" : "Pin this paragraph")
  end

  def pin_body(pin)
    pin.markdown? ? markdown(pin.content) : pin.content
  end

  # Copied by "Copy all": the pin and where it came from.
  def pin_markdown(pin)
    "#{pin.content}\n\n— #{pin.source}, #{l(pin.created_at, format: '%H:%M')}"
  end
end
