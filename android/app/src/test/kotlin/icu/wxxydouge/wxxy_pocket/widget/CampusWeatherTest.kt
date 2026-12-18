package icu.wxxydouge.wxxy_pocket.widget

import java.time.LocalDateTime
import org.junit.Test
import org.junit.Assert.*

class CampusWeatherTest {
    private val now = LocalDateTime.parse("2026-12-14T23:50")
    private val fixture = """{
        "current":{"time":"2026-12-14T23:45","temperature_2m":7.6,"apparent_temperature":5,
                   "weather_code":3,"wind_speed_10m":7,"relative_humidity_2m":50},
        "daily":{"time":["2026-12-14","2026-12-15"],"temperature_2m_min":[1,2],"temperature_2m_max":[8,9]},
        "hourly":{"time":["2026-12-14T23:00","2026-12-15T00:00"],"temperature_2m":[8,6]},
        "rainTime":"2026-12-14T23:45","step":5,"rain":[{"time":"2026-12-15T00:00","mm":0.5}],
        "source":"和风天气","credits":["test"]
    }"""
    @Test fun currentCampusAndNextDay() {
        val model = CampusWeather.parse(fixture, now)
        assertEquals("8°", model.degrees)
        assertTrue(model.tip.contains("带好伞"))
        assertTrue(model.daily.contains("2~9°"))
        assertEquals("00时 6°",model.hourly)
        assertTrue(model.credit.contains("test"))
    }
    @Test fun expiredRainIsHidden() {
        assertFalse(CampusWeather.parse(fixture,now.plusMinutes(11)).tip.contains("带好伞"))
    }
    @Test(expected = IllegalArgumentException::class)
    fun expiredReadingIsRejected() {
        CampusWeather.parse(fixture,now.plusHours(1))
    }
    @Test fun sourceIsCompactAndAccurate() {
        val data = fixture.replace("test", CampusWeather.ATTRIBUTION)
        val model = CampusWeather.parse(data, now)
        assertTrue(model.linked)
        assertEquals("和风天气", model.credit)
        assertEquals("Open-Meteo（备用）",
            CampusWeather.parse(data.replace("和风天气", "Open-Meteo"), now).credit)
    }

    @Test fun windowsAndOptIn() {
        val morning = now.withHour(7)
        val on = mapOf("brief" to 1, "notifyRain" to 1, "hour" to 7)
        assertFalse(WeatherWindow.due(morning, emptyMap<String, Int>(), null, 0).active)
        assertFalse(WeatherWindow.due(now, on, null, 0).active)
        assertFalse(WeatherWindow.due(morning.withHour(6), on, null, 0).active)
        assertTrue(WeatherWindow.due(morning, on, null, 0).brief)
        assertFalse(WeatherWindow.due(morning.withHour(9), on, null, 0).brief)
        val sent = morning.atZone(java.time.ZoneId.of("Asia/Shanghai")).toEpochSecond()
        val day = morning.toLocalDate().toString()
        assertFalse(WeatherWindow.due(morning.plusMinutes(1), on, day, sent).active)
        assertTrue(WeatherWindow.due(morning.plusHours(4), on, day, sent).rain)
        assertTrue(WeatherWindow.due(morning.plusDays(1), on, day, sent).brief)
    }

    @Test fun rainNotificationIsIndependentOfWidget() {
        val w = CampusWeather.parse(fixture, now, showRain = false)
        assertFalse(w.tip.contains("带好伞"))
        assertNotNull(w.rainSoon)
        assertNull(CampusWeather.parse(fixture.replace("0.5", "0.01"), now).rainSoon)
        assertNull(CampusWeather.parse(fixture, now.plusMinutes(11)).rainSoon)
    }
}
