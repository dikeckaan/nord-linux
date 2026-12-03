// SPDX-License-Identifier: GPL-2.0-only
/*
 * campower: bring-up aid. Powers a camera sensor described in the device tree
 * (its supplies, clock and reset line) without its driver, and keeps it on
 * until the module is removed, so the CCI bus can be scanned with i2cdetect.
 *   insmod campower.ko dev=5-0020 rate=24000000 supplies=vddio,vdda,vddd
 */
#include <linux/clk.h>
#include <linux/delay.h>
#include <linux/device.h>
#include <linux/gpio/consumer.h>
#include <linux/i2c.h>
#include <linux/module.h>
#include <linux/pinctrl/consumer.h>
#include <linux/pm_domain.h>
#include <linux/regulator/consumer.h>

static char *dev = "5-0020";
module_param(dev, charp, 0444);
static ulong rate = 24000000;
module_param(rate, ulong, 0444);

static char *names[4] = { "vddio", "vdda", "vddd" };
static int nnames = 3;
module_param_array_named(supplies, names, charp, &nnames, 0444);
static struct regulator *regs[4];
static struct clk *clk;
static struct gpio_desc *reset;
static struct device *d;
static bool attached;
static struct pinctrl *pins;

static int __init campower_init(void)
{
	int i, ret;

	d = bus_find_device_by_name(&i2c_bus_type, NULL, dev);
	if (!d)
		return -ENODEV;

	for (i = 0; i < nnames; i++) {
		regs[i] = regulator_get(d, names[i]);
		if (IS_ERR(regs[i]))
			return PTR_ERR(regs[i]);
		ret = regulator_enable(regs[i]);
		pr_info("campower: %s on: %d (%d uV)\n", names[i], ret,
			regulator_get_voltage(regs[i]));
	}

	/* the sensor's power domain (TITAN_TOP): its MCLK branch needs it */
	if (!d->pm_domain) {
		ret = dev_pm_domain_attach(d, PD_FLAG_ATTACH_POWER_ON);
		pr_info("campower: power domain attach: %d\n", ret);
		attached = ret > 0;
	}

	/* driver core applies "default" only at probe: MCLK pad, reset pin */
	pins = pinctrl_get_select_default(d);
	pr_info("campower: pinctrl default: %ld\n", PTR_ERR_OR_ZERO(pins));

	reset = gpiod_get_optional(d, "reset", GPIOD_OUT_HIGH);	/* in reset */
	if (IS_ERR(reset))
		return PTR_ERR(reset);

	clk = clk_get(d, NULL);
	if (IS_ERR(clk))
		return PTR_ERR(clk);
	clk_set_rate(clk, rate);
	ret = clk_prepare_enable(clk);
	pr_info("campower: clock %lu Hz: %d\n", clk_get_rate(clk), ret);

	usleep_range(1000, 2000);
	gpiod_set_value_cansleep(reset, 0);			/* out of reset */
	msleep(10);
	pr_info("campower: %s powered\n", dev);
	return 0;
}

static void __exit campower_exit(void)
{
	int i;

	gpiod_set_value_cansleep(reset, 1);
	gpiod_put(reset);
	clk_disable_unprepare(clk);
	clk_put(clk);
	for (i = nnames - 1; i >= 0; i--) {
		regulator_disable(regs[i]);
		regulator_put(regs[i]);
	}
	if (!IS_ERR_OR_NULL(pins))
		pinctrl_put(pins);
	if (attached)
		dev_pm_domain_detach(d, true);
	put_device(d);
}

module_init(campower_init);
module_exit(campower_exit);
MODULE_DESCRIPTION("Power a camera sensor from its DT node for bring-up");
MODULE_LICENSE("GPL");
