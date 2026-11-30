require "test_helper"

# Contrast gate: the light and dark blocks in tokens.css (SPEC 014) keep text readable.
class ThemeContrastTest < ActiveSupport::TestCase
  CSS = Rails.root.join("app/assets/stylesheets/tokens.css").read

  # [foreground, background, minimum ratio]
  PAIRS = [
    *%w[bg panel side user].map { |b| ["text", b, 4.5] },
    ["text", "line", 4.5],            # inline code
    *%w[bg panel side].map { |b| ["muted", b, 3.0] },
    *%w[bg panel].map { |b| ["accent", b, 3.0] },
    ["accent-text", "accent", 4.5],   # buttons
    ["on-err", "err", 4.5],           # Stop button
    ["err", "err-bg", 4.5], ["ok", "ok-bg", 4.5], ["warn", "warn-bg", 4.5]
  ].freeze

  # The "/* light */" and "/* dark */" blocks; the OS-dark copy must match the dark one.
  def self.blocks
    %w[light dark].map do |variant|
      body = CSS[%r{/\* #{variant} \*/\s*:root[^{]*\{([^}]*)\}}m, 1]
      [variant, body.to_s.scan(/--([\w-]+):\s*(#[0-9a-fA-F]{6})/).to_h]
    end
  end

  def luminance(hex)
    hex.delete("#").scan(/../).map { |c| c.to_i(16) / 255.0 }
       .map { |c| c <= 0.03928 ? c / 12.92 : ((c + 0.055) / 1.055)**2.4 }
       .zip([0.2126, 0.7152, 0.0722]).sum { |c, w| c * w }
  end

  def ratio(a, b)
    hi, lo = [luminance(a), luminance(b)].sort.reverse
    (hi + 0.05) / (lo + 0.05)
  end

  test "auto mode on a dark OS uses the dark colors" do
    os_dark = CSS[/prefers-color-scheme: dark\)\s*\{\s*:root[^{]*\{([^}]*)\}/m, 1]
    assert_equal self.class.blocks.to_h["dark"], os_dark.scan(/--([\w-]+):\s*(#[0-9a-fA-F]{6})/).to_h
  end

  test "text, muted text, links, buttons and notes have enough contrast in light and dark" do
    failures = []
    self.class.blocks.each do |variant, vars|
      PAIRS.each do |fg, bg, min|
        assert vars[fg] && vars[bg], "#{variant}: missing --#{fg} or --#{bg}"
        r = ratio(vars[fg], vars[bg])
        failures << "#{variant}: --#{fg} on --#{bg} = #{r.round(2)} < #{min}" if r < min
      end
    end
    assert_empty failures, failures.join("\n")
  end

  test "appearance falls back to auto" do
    assert_equal({ mode: "auto" }, Appearance.new(mode: "y").html_data)
    assert_equal "dark", Appearance.new(mode: "dark").mode
  end
end
