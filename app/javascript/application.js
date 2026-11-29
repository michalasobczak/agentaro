// Configure your import map in config/importmap.rb. Read more: https://github.com/rails/importmap-rails
import "@hotwired/turbo-rails"
import "controllers"

// The "⋯" menu (details) closes when clicking outside it.
document.addEventListener("click", (event) => {
  document.querySelectorAll("details.menu[open], details.appearance[open], details.participant[open]").forEach((menu) => {
    if (!menu.contains(event.target)) menu.removeAttribute("open")
  })
})
