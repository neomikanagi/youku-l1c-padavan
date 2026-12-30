<!DOCTYPE html>
<html>
<head>
<title><#Web_Title#> - <#Services_Menu_8#></title>
<meta http-equiv="Content-Type" content="text/html; charset=utf-8">
<meta http-equiv="Pragma" content="no-cache">
<meta http-equiv="Expires" content="-1">

<link rel="shortcut icon" href="images/favicon.ico">
<link rel="icon" href="images/favicon.png">
<link rel="stylesheet" type="text/css" href="/bootstrap/css/bootstrap.min.css">
<link rel="stylesheet" type="text/css" href="/bootstrap/css/main.css">
<link rel="stylesheet" type="text/css" href="/bootstrap/css/engage.itoggle.css">

<script type="text/javascript" src="/jquery.js"></script>
<script type="text/javascript" src="/bootstrap/js/bootstrap.min.js"></script>
<script type="text/javascript" src="/bootstrap/js/engage.itoggle.min.js"></script>
<script type="text/javascript" src="/state.js"></script>
<script type="text/javascript" src="/general.js"></script>
<script type="text/javascript" src="/itoggle.js"></script>
<script type="text/javascript" src="/popup.js"></script>
<script type="text/javascript" src="/help.js"></script>
<script>
var $j = jQuery.noConflict();

$j(document).ready(function() {
	init_itoggle('singbox_enable');
	init_itoggle('singbox_dns');
});

<% login_state_hook(); %>

function initial(){
	show_banner(1);
	show_menu(5,7,8);
	show_footer();
	load_body();
	change_lan_mode();
}

function change_lan_mode(){
	showhide_div('row_lan_list', document.form.singbox_lan_mode.value != '0');
}

function validForm(){
	try {
		JSON.parse(document.form['singbox.config.json'].value);
	} catch (e) {
		// sing-box also accepts comments, so this is a question and not a refusal
		return confirm('<#SingBox_BadJSON#>\n\n' + e.message);
	}
	return true;
}

function applyRule(){
	if (!validForm())
		return;
	showLoading();
	document.form.action_mode.value = " Apply ";
	document.form.current_page.value = "/Advanced_Services_SingBox.asp";
	document.form.next_page.value = "";
	document.form.submit();
}

function done_validating(action){
	refreshpage();
}
</script>
<style>
    .config { resize: vertical; white-space: pre; overflow-x: auto; font-family: 'Courier New', Courier, mono; font-size: 12px; }
    .nav-tabs > li > a { padding-right: 8px; padding-left: 8px; }
</style>
</head>

<body onload="initial();" onunLoad="return unload_body();">

<div class="wrapper">
    <div class="container-fluid" style="padding-right: 0px">
        <div class="row-fluid">
            <div class="span3"><center><div id="logo"></div></center></div>
            <div class="span9" >
                <div id="TopBanner"></div>
            </div>
        </div>
    </div>

    <div id="Loading" class="popup_bg"></div>

    <iframe name="hidden_frame" id="hidden_frame" src="" width="0" height="0" frameborder="0"></iframe>
    <form method="post" name="form" id="ruleForm" action="/start_apply.htm" target="hidden_frame">
    <input type="hidden" name="current_page" value="Advanced_Services_SingBox.asp">
    <input type="hidden" name="next_page" value="">
    <input type="hidden" name="next_host" value="">
    <input type="hidden" name="sid_list" value="LANHostConfig;General;Storage;">
    <input type="hidden" name="group_id" value="">
    <input type="hidden" name="action_mode" value="">
    <input type="hidden" name="action_script" value="">

    <div class="container-fluid">
        <div class="row-fluid">
            <div class="span3">
                <div class="well sidebar-nav side_nav" style="padding: 0px;">
                    <ul id="mainMenu" class="clearfix"></ul>
                    <ul class="clearfix">
                        <li>
                            <div id="subMenu" class="accordion"></div>
                        </li>
                    </ul>
                </div>
            </div>

            <div class="span9">
                <div class="row-fluid">
                    <div class="span12">
                        <div class="box well grad_colour_dark_blue">
                            <h2 class="box_head round_top"><#menu5_6_5#> - <#Services_Menu_8#></h2>
                            <div class="round_bottom">
                                <div class="row-fluid">
                                    <div id="tabMenu" class="submenuBlock"></div>
                                    <div class="alert alert-info" style="margin: 10px;"><#SingBox_Info#></div>

                                    <table width="100%" cellpadding="4" cellspacing="0" class="table">
                                        <tr>
                                            <th width="50%" style="border-top: 0 none"><#SingBox_Status#></th>
                                            <td style="border-top: 0 none; word-break: break-word;"><% nvram_dump("sbstate.txt",""); %></td>
                                        </tr>
                                        <tr>
                                            <th><#SingBox_Enable#></th>
                                            <td>
                                                <div class="main_itoggle">
                                                    <div id="singbox_enable_on_of">
                                                        <input type="checkbox" id="singbox_enable_fake" <% nvram_match_x("", "singbox_enable", "1", "value=1 checked"); %><% nvram_match_x("", "singbox_enable", "0", "value=0"); %>>
                                                    </div>
                                                </div>
                                                <div style="position: absolute; margin-left: -10000px;">
                                                    <input type="radio" name="singbox_enable" id="singbox_enable_1" class="input" value="1" <% nvram_match_x("", "singbox_enable", "1", "checked"); %>/><#checkbox_Yes#>
                                                    <input type="radio" name="singbox_enable" id="singbox_enable_0" class="input" value="0" <% nvram_match_x("", "singbox_enable", "0", "checked"); %>/><#checkbox_No#>
                                                </div>
                                            </td>
                                        </tr>
                                        <tr>
                                            <th><#SingBox_DNS#></th>
                                            <td>
                                                <div class="main_itoggle">
                                                    <div id="singbox_dns_on_of">
                                                        <input type="checkbox" id="singbox_dns_fake" <% nvram_match_x("", "singbox_dns", "1", "value=1 checked"); %><% nvram_match_x("", "singbox_dns", "0", "value=0"); %>>
                                                    </div>
                                                </div>
                                                <div style="position: absolute; margin-left: -10000px;">
                                                    <input type="radio" name="singbox_dns" id="singbox_dns_1" class="input" value="1" <% nvram_match_x("", "singbox_dns", "1", "checked"); %>/><#checkbox_Yes#>
                                                    <input type="radio" name="singbox_dns" id="singbox_dns_0" class="input" value="0" <% nvram_match_x("", "singbox_dns", "0", "checked"); %>/><#checkbox_No#>
                                                </div>
                                            </td>
                                        </tr>
                                        <tr>
                                            <th><#SingBox_LanMode#></th>
                                            <td>
                                                <select name="singbox_lan_mode" class="input" onchange="change_lan_mode();">
                                                    <option value="0" <% nvram_match_x("", "singbox_lan_mode", "0", "selected"); %>><#SingBox_LanMode_0#></option>
                                                    <option value="1" <% nvram_match_x("", "singbox_lan_mode", "1", "selected"); %>><#SingBox_LanMode_1#></option>
                                                    <option value="2" <% nvram_match_x("", "singbox_lan_mode", "2", "selected"); %>><#SingBox_LanMode_2#></option>
                                                </select>
                                            </td>
                                        </tr>
                                        <tr id="row_lan_list" style="display:none">
                                            <th><#SingBox_LanList#></th>
                                            <td>
                                                <input type="text" maxlength="1024" class="input" size="32" name="singbox_lan_list" spellcheck="false" value="<% nvram_get_x("", "singbox_lan_list"); %>">
                                            </td>
                                        </tr>
                                        <tr>
                                            <td colspan="2">
                                                <b>config.json</b>
                                                <textarea rows="28" wrap="off" spellcheck="false" maxlength="65536" class="span12 config" name="singbox.config.json"><% nvram_dump("singbox.config.json",""); %></textarea>
                                            </td>
                                        </tr>
                                        <tr>
                                            <td colspan="2" style="border-top: 0 none;">
                                                <center><input class="btn btn-primary" style="width: 219px" onclick="applyRule();" type="button" value="<#CTL_apply#>" /></center>
                                            </td>
                                        </tr>
                                    </table>
                                </div>
                            </div>
                        </div>
                    </div>
                </div>
            </div>
        </div>
    </div>
    </form>

    <div id="footer"></div>
</div>
</body>
</html>
