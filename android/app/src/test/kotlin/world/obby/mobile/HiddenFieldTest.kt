package world.obby.mobile

import org.junit.Test

class HiddenFieldTest {
    @Test
    fun `the plugin for calls still has every field that we read`() {
        HiddenField.entries.forEach { it.find() }
    }
}
