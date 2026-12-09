import { Controller } from "@hotwired/stimulus"

// Gráficos de los informes con Chart.js (ADR-0019): donut por categoría
// (US-0305) y barras mensuales con línea de balance (US-0306).
// - Igual que balance_chart: la librería se importa al conectar, los colores
//   salen de los tokens CSS y se redibuja al cambiar claro/oscuro.
// - datasets: [{ label, data (céntimos), colors (tokens, donut) | color (token),
//   type ("bar" | "line") }]
// - El canvas no es accesible: el resumen va en aria-label y los datos, en la
//   tabla que acompaña al gráfico.
export default class extends Controller {
  static targets = ["canvas"]
  static values = {
    kind: { type: String, default: "doughnut" },
    labels: Array,
    datasets: Array,
    currency: String,
    locale: { type: String, default: "es-ES" }
  }

  async connect() {
    const { default: Chart } = await import("chartjs")
    if (!this.element.isConnected) return

    this.Chart = Chart
    this.render()
    this.themeObserver = new MutationObserver(() => this.render())
    this.themeObserver.observe(document.documentElement, { attributes: true, attributeFilter: ["class"] })
  }

  disconnect() {
    this.themeObserver?.disconnect()
    this.chart?.destroy()
    this.chart = null
  }

  render() {
    const css = getComputedStyle(document.documentElement)
    const color = (name) => css.getPropertyValue(name).trim()
    const money = new Intl.NumberFormat(this.localeValue, { style: "currency", currency: this.currencyValue })
    const label = (item) => `${item.dataset.label || item.label}: ${minus(money.format(item.raw / 100))}`

    this.chart?.destroy()
    this.chart = new this.Chart(this.canvasTarget, this.kindValue === "doughnut" ?
      this.doughnut(color, label) : this.bars(color, label))
  }

  doughnut(color, label) {
    return {
      type: "doughnut",
      data: {
        labels: this.labelsValue,
        datasets: this.datasetsValue.map((dataset) => ({
          data: dataset.data,
          backgroundColor: dataset.colors.map(color),
          borderColor: color("--color-surface"),
          borderWidth: dataset.data.length > 1 ? 2 : 0
        }))
      },
      options: {
        animation: false,
        responsive: true,
        maintainAspectRatio: false,
        cutout: "60%",
        plugins: {
          legend: { display: false },
          tooltip: { callbacks: { label } }
        }
      }
    }
  }

  bars(color, label) {
    const compact = new Intl.NumberFormat(this.localeValue, { style: "currency", currency: this.currencyValue, maximumFractionDigits: 0, notation: "compact" })
    const ink = color("--color-ink")
    return {
      type: "bar",
      data: {
        labels: this.labelsValue,
        datasets: this.datasetsValue.map((dataset) => {
          const line = dataset.type === "line"
          const tone = color(dataset.color)
          return {
            type: line ? "line" : "bar",
            label: dataset.label,
            data: dataset.data,
            backgroundColor: line ? tone : withAlpha(tone, 0.85),
            borderColor: tone,
            borderWidth: line ? 2 : 0,
            pointRadius: line ? 2 : 0,
            tension: 0,
            order: line ? 0 : 1
          }
        })
      },
      options: {
        animation: false,
        responsive: true,
        maintainAspectRatio: false,
        interaction: { mode: "index", intersect: false },
        plugins: {
          legend: { labels: { color: ink, boxWidth: 12 } },
          tooltip: { callbacks: { label } }
        },
        scales: {
          x: { ticks: { color: ink, maxRotation: 0, autoSkipPadding: 8 }, grid: { display: false } },
          y: {
            ticks: { color: ink, maxTicksLimit: 6, callback: (cents) => minus(compact.format(cents / 100)) },
            grid: { color: withAlpha(color("--color-line"), 0.3) }
          }
        }
      }
    }
  }
}

// Los tokens son hexadecimales (#rrggbb); color-mix() no vale en todos los canvas
function withAlpha(hex, alpha) {
  const value = hex.replace("#", "")
  if (!/^[0-9a-f]{6}$/i.test(value)) return hex
  const [r, g, b] = [0, 2, 4].map((start) => parseInt(value.slice(start, start + 2), 16))
  return `rgba(${r}, ${g}, ${b}, ${alpha})`
}

// Signo menos tipográfico, como MoneyComponent
function minus(text) {
  return text.replace(/^-/, "−")
}
