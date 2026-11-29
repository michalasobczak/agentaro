require "test_helper"

# SPEC 008 contrast gate: every theme x variant in themes.css keeps text readable.
class ThemeContrastTest < ActiveSupport::TestCase
  CSS = Rails.root.join("app/assets/stylesheets/themes.css").read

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

  def self.blocks
    CSS.scan(/^\[data-theme="(\w+)"\]\[data-variant="(\w+)"\]\s*\{([^}]*)\}/m).map do |theme, variant, body|
      [theme, variant, body.scan(/--([\w-]+):\s*(#[0-9a-fA-F]{6})/).to_h]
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

  test "every theme has a light and a dark variant" do
    found = self.class.blocks.map { |t, v, _| [t, v] }
    Appearance::THEMES.product(Appearance::VARIANTS).each do |pair|
      assert_includes found, pair, "missing #{pair.join(' ')}"
    end
  end

  test "text, muted text, links, buttons and notes have enough contrast in every theme" do
    failures = []
    self.class.blocks.each do |theme, variant, vars|
      PAIRS.each do |fg, bg, min|
        assert vars[fg] && vars[bg], "#{theme}/#{variant}: missing --#{fg} or --#{bg}"
        r = ratio(vars[fg], vars[bg])
        failures << "#{theme}/#{variant}: --#{fg} on --#{bg} = #{r.round(2)} < #{min}" if r < min
      end
    end
    assert_empty failures, failures.join("\n")
  end

  test "appearance falls back to default/auto and resolves the variant" do
    assert_equal({ theme: "default", mode: "auto", variant: "light" }, Appearance.new(theme: "x", mode: "y").html_data)
    assert_equal "dark", Appearance.new(mode: "dark", variant: "light").variant
    assert_equal "dark", Appearance.new(mode: "auto", variant: "dark").variant
  end
end
