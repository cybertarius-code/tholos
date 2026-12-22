import { Controller } from "@hotwired/stimulus"

// Evolución del patrimonio con Chart.js (US-0509, ADR-0019): área apilada por
// clase, con los pasivos por debajo de cero, y encima la línea del neto.
// - Igual que balance_chart: la librería se importa al conectar, los colores
//   salen de los tokens CSS y se redibuja al cambiar claro/oscuro.
// - areas: [{ label, color (token), fill, data (céntimos o null) }]; null = un
//   snapshot de solo totales, que no tiene composición.
// - El canvas no es accesible: el resumen va en aria-label y los datos, en la
//   tabla que acompaña al gráfico.
export default class extends Controller {
  static targets = ["canvas"]
  static values = { labels: Array, net: Object, areas: Array, currency: String, locale: { type: String, default: "es-ES" } }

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
    const compact = new Intl.NumberFormat(this.localeValue, { style: "currency", currency: this.currencyValue, maximumFractionDigits: 0, notation: "compact" })
    const ink = color("--color-ink")
    const narrow = this.element.clientWidth < 480

    const areas = this.areasValue.map(({ label, color: token, fill, data }) => ({
      label, data, fill,
      stack: "composition",
      borderColor: color(token),
      backgroundColor: withAlpha(color(token), 0.35),
      borderWidth: 1,
      // Un punto suelto, sin vecinos, no dibuja área: que al menos se vea
      pointRadius: data.map((value, index) => isolated(data, index) ? 3 : 0),
      pointHoverRadius: 3,
      tension: 0,
      order: 1
    }))
    const net = {
      label: this.netValue.label,
      data: this.netValue.data,
      stack: "net",
      borderColor: ink,
      backgroundColor: ink,
      borderWidth: 2.5,
      fill: false,
      pointRadius: this.netValue.data.length > 36 ? 0 : 2.5,
      pointHoverRadius: 4,
      tension: 0,
      order: 0
    }

    this.chart?.destroy()
    this.chart = new this.Chart(this.canvasTarget, {
      type: "line",
      data: { labels: this.labelsValue, datasets: [...areas, net] },
      options: {
        animation: false,
        responsive: true,
        maintainAspectRatio: false,
        interaction: { mode: "index", intersect: false },
        plugins: {
          legend: { labels: { color: ink, boxWidth: 12 } },
          tooltip: { callbacks: { label: (item) => `${item.dataset.label}: ${minus(money.format(item.raw / 100))}` } }
        },
        scales: {
          x: { ticks: { color: ink, maxTicksLimit: narrow ? 3 : 8, maxRotation: 0, autoSkipPadding: 12 }, grid: { display: false } },
          y: {
            stacked: true,
            ticks: { color: ink, maxTicksLimit: 6, callback: (cents) => minus(compact.format(cents / 100)) },
            grid: { color: withAlpha(color("--color-line"), 0.3) }
          }
        }
      }
    })
  }
}

function isolated(data, index) {
  return data[index] !== null && (data[index - 1] ?? null) === null && (data[index + 1] ?? null) === null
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
