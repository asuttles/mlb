#!/usr/bin/env perl

#===============================================================================
#
#                               __  __ _     ____  
#                              |  \/  | |   | __ ) 
#                              | |\/| | |   |  _ \ 
#                              | |  | | |___| |_) |
#                              |_|  |_|_____|____/
#                                    MATCHUPS
#
#  DESCRIPTION:
#      Retrieves the current MLB schedule from the MLB Stats API and displays
#      game matchups, probable pitchers, team records, and game start times.
#
#      Game times are converted from UTC to Eastern Time. Pitcher records are
#      obtained through additional API queries.
#
#  MLB API:
#      Public information about the MLB API may be found at:
#            https://github.com/pseudo-r/Public-MLB-API#people-players
#
# REQUIREMENTS:
#      Perl 5
#      HTTP::Tiny
#      JSON::PP
#      DateTime::Format::ISO8601
#      Text::Unidecode
#      Getopt::Long
#
#      AUTHOR: Andrew Suttles
#
#      LICENSE:
#      BSD 2-Clause License
#
#      Copyright (c) 2026 Andrew Suttles
#
#      Redistribution and use in source and binary forms, with or without
#      modification, are permitted provided that the following conditions
#      are met:
#
#      1. Redistributions of source code must retain the above copyright
#         notice, this list of conditions and the following disclaimer.
#
#      2. Redistributions in binary form must reproduce the above copyright
#         notice, this list of conditions and the following disclaimer in the
#         documentation and/or other materials provided with the distribution.
#
#      THIS SOFTWARE IS PROVIDED BY THE COPYRIGHT HOLDERS AND CONTRIBUTORS
#      "AS IS" AND ANY EXPRESS OR IMPLIED WARRANTIES, INCLUDING, BUT NOT
#      LIMITED TO, THE IMPLIED WARRANTIES OF MERCHANTABILITY AND FITNESS FOR
#      A PARTICULAR PURPOSE ARE DISCLAIMED.
#
#===============================================================================

use strict;
use warnings;

use HTTP::Tiny;
use JSON "decode_json";
use DateTime::Format::ISO8601;
use Text::Unidecode;
use Getopt::Long;
    
use Data::Dumper;		# Debugging
use Time::HiRes "time";


# MLB Stats API URL
our $base_url = 'https://statsapi.mlb.com/api/v1/';
our $matchups_url  = $base_url . 'schedule?sportId=1&hydrate=probablePitcher';
our $standings_url = $base_url . 'standings?leagueId=103,104&season=2026&standingsTypes=regularSeason';
    
# Create a global HTTP client
our $HTTP = HTTP::Tiny->new();

# MLB Division Names
my %DIVISION = (
    0 => 'American League East',
    1 => 'American League Central',
    2 => 'American League West',
    3 => 'National League East',
    4 => 'National League Central',
    5 => 'National League West',
);

# Return array of MLB Games
sub get_games_list {

    # Fetch Game Data
    my $response = $HTTP->get($matchups_url);

    die "Failed to retrieve MLB Game List.\n" . "$response->{content}\n"
	unless $response->{success};

    # Convert Content to JSON & Strip Out Array of Today's Games - {dates}[0]
    return @{ decode_json($response->{content})->{dates}[0]{games} };
}


# Return (Team Name, Wins, Losses, Score)
sub get_team_info {

    my ($team) = @_;

    return ($team->{team}{name},
	    $team->{leagueRecord}{wins},
	    $team->{leagueRecord}{losses},
	    $team->{score} // '');
}


# Return (Pitcher Name, Wins, Losses, ERA)
sub get_pitcher_info {

    my ($pitcher) = @_;

    my $data;
    my $name = unidecode $pitcher->{fullName};

    if ($pitcher->{id}) {

	my $stats = $HTTP->get(
	    "https://statsapi.mlb.com/api/v1/people/" . $pitcher->{id} .
	    "/stats?stats=season&group=pitching");

	die "Failed to retrieve Pitcher Stats.\n" . "$stats->{content}\n"
	    unless $stats->{success};

	$data = decode_json($stats->{content})
	    ->{stats}[0]{splits}[0]{stat};
    }
    
    return ($name         // 'TBD',
	    $data->{wins}   // '?',
	    $data->{losses} // '?',
	    $data->{era}    // 'UNK');
}


# Get Game Status or Start Time (Eastern TZ)
sub get_game_status {

    my ($game) = @_;

    # Get the Game Start Time (Strip Z Time from DateTime)
    my $time =
	DateTime::Format::ISO8601->parse_datetime($game->{gameDate});

    # Get the Game Status Code
    my $status = $game->{status}{statusCode};

    # Set the Status Code (or Format TZ for Game Start)
    if ($status eq 'I') {
	$time = 'LIVE';
    }
    elsif ($status eq 'F') {
	$time = 'FINAL';
    }
    elsif ($status eq 'DI') {
	$time = 'DELAY';
    }
    else {
	$time = $time->set_time_zone('America/New_York')->strftime("%I:%M %p");
    }
						  
    return $time;
}


# Print Matchups for all of Today's Games
sub print_matchups {
    
    # Print the Number of Games
    my @games = get_games_list();
    print "\nThere are " . scalar(@games) . " MLB games today:\n\n";

    # Print the Matchups
    for my $game (@games) {
	
	# Get Game Time in ET (or status, if active)
	my $game_status = get_game_status $game;
	
	# Collect Team Names and Win-Loss Records
	my ($v_name, $v_wins, $v_loss, $v_score) = get_team_info $game->{teams}{away};
	my ($h_name, $h_wins, $h_loss, $h_score) = get_team_info $game->{teams}{home};

	# Collect Pitcher Names and Win-Loss Records
	my ($vp, $vp_wins, $vp_loss, $vp_era) =
	    get_pitcher_info $game->{teams}{away}{probablePitcher};
	my ($hp, $hp_wins, $hp_loss, $hp_era) =
	    get_pitcher_info $game->{teams}{home}{probablePitcher};

	# Print Team Matchup	
	printf(" %-35s %-5s  [%s]\n %-35s %-5s\n",
	       "$v_name ($v_wins-$v_loss)", $v_score, $game_status,
	       "$h_name ($h_wins-$h_loss)", $h_score);

	# Print Pitching Matchup
	print "    > $vp $vp_wins-$vp_loss ($vp_era)\n" .
	    "    > $hp $hp_wins-$hp_loss ($hp_era)\n\n";
    }
}

sub get_standings_data {

    # Fetch Data
    my $response = $HTTP->get($standings_url);

    die "Failed to retrieve MLB standings.\n" . "$response->{content}\n"
	unless $response->{success};

    my $data = decode_json($response->{content});
    
    return $data;
}

# Print Division Heading
sub print_division_heading {
    my ($i) = @_;
    print "\n        $DIVISION{$i}\n" .
	"---------------------------------------\n";
}

# Print Divisional Records
sub print_division_listing {

    my ($teams) = @_;

    print "\nTeam         GP Win Loss  Pct  GB  Strk\n";

    foreach my $team (@$teams) {
	printf( "%-12s %-3d %-3d %-3d %-3s  %-4s  %s\n",
		$team->{team}->{name},
		$team->{gamesPlayed},
		$team->{wins},
		$team->{losses},
		$team->{winningPercentage},
		$team->{divisionGamesBack},
		$team->{streak}{streakCode});
    }
}

# Print MLB Standings
sub print_standings {

    my $data = get_standings_data();
    
    for my $i (0..5) {
	print_division_heading($i);
	print_division_listing($data->{records}[$i]{teamRecords});
    }
}

# Main Program - Handle CLI Switches
sub main {

    my $matchups;
    my $standings;

    GetOptions(
	'matchups|m' => \$matchups,
	'standings|s' => \$standings,
	);

    if ($matchups) {
	print_matchups();
    }
    elsif ($standings) {
	print_standings();
    }
    else {
	die "Usage: $0 --matchups | --standings\n";
    }
}

# Program Driver
main();

